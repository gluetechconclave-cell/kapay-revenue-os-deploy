#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "time"
require "digest"

module ACATEvidenceDrift
  STATUSES = %w[discovered configured connected tested production_approved degraded retired].freeze
  COSTS = %w[free existing_quota paid unknown].freeze
  ALLOWED_FIELDS = %w[id provider status contract_version scopes capabilities read_only cost_class evidence_at fingerprint].freeze

  module_function

  def fail!(message)
    raise ArgumentError, message
  end

  def parse_time(value, label)
    fail!("#{label} must be an ISO-8601 timestamp") unless value.is_a?(String)
    Time.iso8601(value)
  rescue ArgumentError
    fail!("#{label} must be an ISO-8601 timestamp")
  end

  def normalize(snapshot, label)
    fail!("#{label} must be an object") unless snapshot.is_a?(Hash)
    observed_at = parse_time(snapshot["observed_at"], "#{label}.observed_at")
    integrations = snapshot["integrations"]
    fail!("#{label}.integrations must be an array") unless integrations.is_a?(Array)
    ids = {}
    normalized = integrations.map do |item|
      fail!("#{label} integration must be an object") unless item.is_a?(Hash)
      unknown = item.keys - ALLOWED_FIELDS
      fail!("unsupported fields in #{label} integration: #{unknown.join(",")}") unless unknown.empty?
      id = item["id"]
      fail!("integration id must be a non-empty string") unless id.is_a?(String) && !id.strip.empty?
      fail!("duplicate integration id: #{id}") if ids[id]
      ids[id] = true
      fail!("invalid status for #{id}") unless STATUSES.include?(item["status"])
      fail!("invalid cost_class for #{id}") unless COSTS.include?(item["cost_class"])
      %w[provider contract_version fingerprint].each do |field|
        value = item[field]
        fail!("#{id}.#{field} must be a string") unless value.is_a?(String) && !value.empty?
      end
      %w[scopes capabilities].each do |field|
        value = item[field]
        fail!("#{id}.#{field} must be an array of strings") unless value.is_a?(Array) && value.all? { |v| v.is_a?(String) }
      end
      fail!("#{id}.read_only must be boolean") unless [true, false].include?(item["read_only"])
      evidence_at = parse_time(item["evidence_at"], "#{id}.evidence_at")
      fail!("#{id}.evidence_at cannot be in the future") if evidence_at > observed_at
      item.merge("_evidence_time" => evidence_at)
    end
    [observed_at, normalized]
  end

  def downstream_map(dependencies, ids)
    fail!("dependencies must be an array") unless dependencies.is_a?(Array)
    graph = Hash.new { |h, k| h[k] = [] }
    dependencies.each do |edge|
      fail!("dependency must contain from/to") unless edge.is_a?(Hash) && edge["from"].is_a?(String) && edge["to"].is_a?(String)
      fail!("unknown dependency node") unless ids.include?(edge["from"]) && ids.include?(edge["to"])
      graph[edge["from"]] << edge["to"]
    end
    graph
  end

  def blast_radius(start, graph)
    seen = {}
    queue = graph[start].dup
    until queue.empty?
      node = queue.shift
      next if seen[node]
      seen[node] = true
      queue.concat(graph[node])
    end
    seen.keys.sort
  end

  def analyze(input)
    fail!("input must be an object") unless input.is_a?(Hash)
    freshness = input["freshness_hours"]
    fail!("freshness_hours must be a positive number") unless freshness.is_a?(Numeric) && freshness.positive?
    previous_at, previous = normalize(input["previous"], "previous")
    current_at, current = normalize(input["current"], "current")
    fail!("current snapshot must not predate previous snapshot") if current_at < previous_at

    prev = previous.to_h { |x| [x["id"], x] }
    curr = current.to_h { |x| [x["id"], x] }
    ids = (prev.keys + curr.keys).uniq
    graph = downstream_map(input.fetch("dependencies", []), ids)
    findings = []
    add = lambda do |code, id, severity, details|
      findings << { "code" => code, "integration_id" => id, "severity" => severity,
                    "details" => details, "blast_radius" => blast_radius(id, graph) }
    end

    (prev.keys - curr.keys).sort.each { |id| add.call("integration_removed", id, "critical", "Integration absent from current snapshot") }
    (curr.keys - prev.keys).sort.each { |id| add.call("integration_added", id, "info", "Newly observed integration; connectivity is not implied") }

    (prev.keys & curr.keys).sort.each do |id|
      a = prev[id]
      b = curr[id]
      if a["status"] != b["status"]
        severity = b["status"] == "degraded" || b["status"] == "retired" ? "critical" : "warning"
        add.call("status_changed", id, severity, "#{a["status"]} -> #{b["status"]}")
      end
      if a["contract_version"] != b["contract_version"] || a["fingerprint"] != b["fingerprint"]
        add.call("contract_drift", id, "warning",
                 "contract_version #{a["contract_version"]} -> #{b["contract_version"]}; fingerprint changed=#{a["fingerprint"] != b["fingerprint"]}")
      end
      removed_scopes = a["scopes"] - b["scopes"]
      added_scopes = b["scopes"] - a["scopes"]
      add.call("scope_removed", id, "warning", removed_scopes.sort.join(",")) unless removed_scopes.empty?
      add.call("scope_added", id, "warning", added_scopes.sort.join(",")) unless added_scopes.empty?
      if a["read_only"] && !b["read_only"]
        add.call("read_only_boundary_changed", id, "critical", "Adapter is no longer declared read-only")
      end
      if a["cost_class"] != b["cost_class"]
        severity = b["cost_class"] == "paid" ? "critical" : "warning"
        add.call("cost_class_changed", id, severity, "#{a["cost_class"]} -> #{b["cost_class"]}")
      end
    end

    current.each do |item|
      age_hours = ((current_at - item["_evidence_time"]) / 3600.0).round(2)
      if age_hours > freshness
        add.call("stale_evidence", item["id"], "warning", "Evidence age #{age_hours}h exceeds #{freshness}h")
      end
    end

    findings.sort_by! { |f| [{ "critical" => 0, "warning" => 1, "info" => 2 }.fetch(f["severity"]), f["integration_id"], f["code"]] }
    canonical = JSON.generate({ "previous" => input["previous"], "current" => input["current"],
                                "dependencies" => input.fetch("dependencies", []), "freshness_hours" => freshness })
    {
      "schema" => "acat.evidence_drift_report",
      "version" => 1,
      "observed_at" => current_at.iso8601,
      "snapshot_pair" => { "previous" => input["previous"]["snapshot_id"], "current" => input["current"]["snapshot_id"] },
      "summary" => { "integrations_compared" => (prev.keys & curr.keys).length,
                     "findings" => findings.length,
                     "critical" => findings.count { |f| f["severity"] == "critical" },
                     "warning" => findings.count { |f| f["severity"] == "warning" },
                     "info" => findings.count { |f| f["severity"] == "info" } },
      "findings" => findings,
      "recommendations" => recommendations(findings),
      "execution" => { "network_access" => false, "credential_access" => false,
                       "provider_actions" => false, "production_mutations" => false },
      "input_digest" => Digest::SHA256.hexdigest(canonical)
    }
  end

  def recommendations(findings)
    findings.map do |f|
      action = case f["code"]
               when "integration_removed" then "Verify inventory source and ownership before reconnecting; do not recreate automatically."
               when "contract_drift" then "Run adapter contract fixtures against the observed version and review the diff."
               when "scope_added", "scope_removed" then "Review least-privilege authorization and provider consent before changing scopes."
               when "stale_evidence" then "Schedule an authorized read-only refresh; do not infer connectivity from stale evidence."
               when "cost_class_changed" then "Block paid fallback until explicit budget approval."
               when "read_only_boundary_changed" then "Quarantine the adapter from automatic routing pending security review."
               when "status_changed" then "Inspect provider health and dependent capabilities; require evidence before lifecycle promotion."
               else "Review the newly observed integration and register ownership, contract and evidence."
               end
      { "integration_id" => f["integration_id"], "finding" => f["code"], "action" => action }
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse(STDIN.read)
    puts JSON.pretty_generate(ACATEvidenceDrift.analyze(input))
  rescue JSON::ParserError, ArgumentError => e
    warn "ACAT evidence drift: #{e.message}"
    exit 2
  end
end
