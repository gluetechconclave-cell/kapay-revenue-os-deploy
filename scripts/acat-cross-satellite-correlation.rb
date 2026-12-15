# frozen_string_literal: true

require "json"
require "digest"
require "time"

module Acat
  module CrossSatelliteCorrelation
    PROVIDERS = {
      "github" => %w[repository pull_request workflow_run],
      "cloudflare" => %w[pages_project pages_deployment worker],
      "supabase" => %w[project migration_ledger edge_functions advisor_findings]
    }.freeze
    LINK_KEYS = %w[commit_sha source_sha deployment_id project_ref migration_id workflow_run_id].freeze
    SEMANTIC_KEYS = %w[commit_sha source_sha deployment_id project_ref migration_id workflow_run_id conclusion status version].freeze

    module_function

    def canonical_digest(value)
      Digest::SHA256.hexdigest(JSON.generate(value))
    end

    def validate_record(record, now:)
      raise ArgumentError, "evidence must be an object" unless record.is_a?(Hash)
      provider = record.fetch("provider")
      resource_type = record.fetch("resource_type")
      raise ArgumentError, "unknown provider/resource" unless PROVIDERS.fetch(provider, []).include?(resource_type)
      observed = Time.iso8601(record.fetch("observed_at")).utc
      expires = Time.iso8601(record.fetch("expires_at")).utc
      raise ArgumentError, "future observation" if observed > now
      raise ArgumentError, "expired evidence" if expires <= now || expires <= observed
      status = record.fetch("status")
      raise ArgumentError, "invalid evidence status" unless %w[observed unavailable error].include?(status)
      facts = record.fetch("facts", {})
      raise ArgumentError, "facts must be an object" unless facts.is_a?(Hash)
      clean = facts.each_with_object({}) do |(key, value), out|
        next unless value.nil? || value.is_a?(String) || value.is_a?(Numeric) || value == true || value == false
        next if key.to_s.match?(/token|secret|password|authorization|cookie|email|phone|address|payload|body|raw.?log/i)
        out[key.to_s] = value
      end.sort.to_h
      envelope = {
        "schema_version"=>"1.0","provider"=>provider,"resource_type"=>resource_type,
        "resource_id"=>record.fetch("resource_id").to_s,"request_id"=>record.fetch("request_id").to_s,
        "observed_at"=>observed.iso8601,"expires_at"=>expires.iso8601,"status"=>status,
        "facts"=>status == "observed" ? clean : {}
      }
      raise ArgumentError, "invalid evidence identity" if envelope["resource_id"].empty? || envelope["request_id"].length < 8
      expected = canonical_digest(envelope)
      raise ArgumentError, "evidence digest mismatch" unless record.fetch("evidence_digest") == expected
      envelope.merge("evidence_digest"=>expected)
    end

    def correlate(records, now: Time.now.utc)
      raise ArgumentError, "records must be an array" unless records.is_a?(Array)
      normalized = records.map { |r| validate_record(r, now: now) }
      identities = normalized.map { |r| [r["provider"],r["resource_type"],r["resource_id"],r["request_id"]] }
      raise ArgumentError, "duplicate evidence identity" unless identities.uniq.length == identities.length

      nodes = normalized.map do |r|
        id = [r["provider"],r["resource_type"],r["resource_id"]].join(":")
        {"id"=>id,"provider"=>r["provider"],"resource_type"=>r["resource_type"],
         "resource_id"=>r["resource_id"],"evidence_digest"=>r["evidence_digest"],"status"=>r["status"]}
      end.sort_by { |n| n["id"] }
      edges = []
      conflicts = []
      unknowns = []

      normalized.each_with_index do |left, i|
        ((i + 1)...normalized.length).each do |j|
          right = normalized[j]
          next if left["provider"] == right["provider"]
          next unless left["status"] == "observed" && right["status"] == "observed"
          LINK_KEYS.each do |key|
            lv, rv = left["facts"][key], right["facts"][key]
            next if lv.nil? || rv.nil? || lv.to_s.empty? || rv.to_s.empty?
            if lv.to_s == rv.to_s
              edges << {"from"=>[left["provider"],left["resource_type"],left["resource_id"]].join(":"),
                        "to"=>[right["provider"],right["resource_type"],right["resource_id"]].join(":"),
                        "key"=>key,"value"=>lv.to_s}
            end
          end
        end
      end

      normalized.each do |r|
        if r["status"] != "observed"
          unknowns << "#{r['provider']}:#{r['resource_type']}:#{r['resource_id']} status=#{r['status']}"
        end
      end

      SEMANTIC_KEYS.each do |key|
        values = normalized.select { |r| r["status"] == "observed" && r["facts"].key?(key) }
                           .map { |r| r["facts"][key].to_s }.uniq.sort
        conflicts << {"key"=>key,"values"=>values} if values.length > 1
      end

      edges.sort_by! { |e| [e["from"],e["to"],e["key"],e["value"]] }
      conflicts.sort_by! { |c| c["key"] }
      unknowns.sort!
      status = if !conflicts.empty?
                 "conflict"
               elsif !unknowns.empty?
                 "unknown"
               elsif !edges.empty?
                 "correlated"
               else
                 "isolated"
               end
      report = {"schema_version"=>"1.0","status"=>status,"nodes"=>nodes,"edges"=>edges,
                "conflicts"=>conflicts,"unknowns"=>unknowns,
                "execution"=>"not_executed","provider_mutations"=>false}
      report["report_digest"] = canonical_digest(report)
      report
    end
  end
end
