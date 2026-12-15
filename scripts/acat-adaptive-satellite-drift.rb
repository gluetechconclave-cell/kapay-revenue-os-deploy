# frozen_string_literal: true
require "json"
require "time"
require "digest"

module ACAT
  module CrossSatelliteCorrelation
    PROVIDERS = %w[github cloudflare supabase].freeze
    SENSITIVE_KEY = /(?:access[_-]?token|api[_-]?key|authorization|client[_-]?secret|password|private[_-]?key|service[_-]?role)/i
    module_function

    def canonical(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |k, out| out[k] = canonical(value[k]) }
      when Array then value.map { |v| canonical(v) }
      else value
      end
    end

    def digest(value)
      Digest::SHA256.hexdigest(JSON.generate(canonical(value)))
    end

    def evaluate(graph, now: Time.now.utc)
      errors = []
      return result(false, ["graph_must_be_object"], [], []) unless graph.is_a?(Hash)
      errors << "unsupported_schema_version" unless graph["schema_version"] == "1.0"
      graph_time = parse_time(graph["observed_at"])
      errors << "graph_observed_at_invalid" unless graph_time
      if graph_time
        graph_age = now.to_f - graph_time.to_f
        errors << "graph_observed_at_from_future" if graph_age < -60
        errors << "graph_observed_at_stale" if graph_age > 86_400
      end
      nodes = graph["nodes"]
      edges = graph["edges"]
      return result(false, errors + ["nodes_must_be_nonempty_array"], [], []) unless nodes.is_a?(Array) && !nodes.empty?
      return result(false, errors + ["edges_must_be_array"], [], []) unless edges.is_a?(Array)

      policy = graph["correlation_policy"].is_a?(Hash) ? graph["correlation_policy"] : {}
      max_age = integer_or(policy["freshness_window_seconds"], 86_400)
      skew = integer_or(policy["future_clock_skew_seconds"], 60)
      node_map = {}
      node_ids = []
      nodes.each_with_index do |node, index|
        prefix = "nodes[#{index}]"
        unless node.is_a?(Hash)
          errors << "#{prefix}_must_be_object"
          next
        end
        id = node["id"]
        errors << "#{prefix}_id_missing" unless nonblank?(id)
        errors << "#{prefix}_duplicate_id" if nonblank?(id) && node_ids.include?(id)
        node_ids << id if nonblank?(id)
        node_map[id] = node if nonblank?(id)
        errors << "#{prefix}_provider_unsupported" unless PROVIDERS.include?(node["provider"])
        %w[resource_type resource_id status].each { |key| errors << "#{prefix}_#{key}_missing" unless nonblank?(node[key]) }
        errors << "#{prefix}_facts_must_be_object" unless node["facts"].is_a?(Hash)
        time = parse_time(node["observed_at"])
        if time
          age = now.to_f - time.to_f
          errors << "#{prefix}_evidence_from_future" if age < -skew
          errors << "#{prefix}_evidence_stale" if age > max_age
        else
          errors << "#{prefix}_observed_at_invalid"
        end
        errors << "#{prefix}_sensitive_key_detected" if node["facts"].is_a?(Hash) && sensitive?(node["facts"])
      end

      edge_ids = []
      edge_results = []
      edges.each_with_index do |edge, index|
        prefix = "edges[#{index}]"
        unless edge.is_a?(Hash)
          errors << "#{prefix}_must_be_object"
          next
        end
        id = edge["id"]
        errors << "#{prefix}_id_missing" unless nonblank?(id)
        errors << "#{prefix}_duplicate_id" if nonblank?(id) && edge_ids.include?(id)
        edge_ids << id if nonblank?(id)
        source = node_map[edge["from"]]
        target = node_map[edge["to"]]
        errors << "#{prefix}_source_missing" unless source
        errors << "#{prefix}_target_missing" unless target
        evidence = edge["evidence"]
        errors << "#{prefix}_evidence_refs_invalid" unless evidence.is_a?(Array) && evidence.include?(edge["from"]) && evidence.include?(edge["to"])
        next unless source && target
        validation_error = validate_relation(edge, source, target)
        errors << "#{prefix}_#{validation_error}" if validation_error
        edge_results << {"id"=>id,"relation"=>edge["relation"],"status"=>edge["status"],"from"=>edge["from"],"to"=>edge["to"],"digest"=>digest(edge)}
      end

      findings = derive_findings(nodes, edges)
      result(errors.empty?, errors, edge_results, findings)
    end

    def validate_relation(edge, source, target)
      case edge["relation"]
      when "head_matches_commit"
        return "head_commit_mismatch" unless source.dig("facts", "head_sha") == target.dig("facts", "sha")
        return "head_edge_not_verified" unless edge["status"] == "verified"
      when "validated_by_exact_commit"
        return "workflow_commit_mismatch" unless source.dig("facts", "sha") == target.dig("facts", "commit_sha")
        return "workflow_checks_not_successful" unless target["status"] == "success" && target.dig("facts", "failed").to_i.zero?
        return "workflow_edge_not_verified" unless edge["status"] == "verified"
      when "deployed_as_preview"
        return "deployment_commit_mismatch" unless source.dig("facts", "sha") == target.dig("facts", "commit_sha")
        return "deployment_not_successful" unless target["status"] == "success" && target.dig("facts", "stage") == "deploy"
        return "deployment_not_preview" unless target.dig("facts", "environment") == "preview"
        return "deployment_edge_not_verified" unless edge["status"] == "verified"
      when "skipped_by_branch_policy"
        return "skip_commit_mismatch" unless source.dig("facts", "sha") == target.dig("facts", "commit_sha")
        return "skip_reason_missing" unless target["status"] == "skipped" && target.dig("facts", "skip_reason") == "branch_config"
        return "skip_edge_not_verified" unless edge["status"] == "verified"
      when "contains_migration_ledger"
        return "migration_parent_provider_mismatch" unless source["provider"] == "supabase" && target["provider"] == "supabase"
      when "hosts_edge_function"
        return "function_parent_provider_mismatch" unless source["provider"] == "supabase" && target["provider"] == "supabase"
      when "contains_table_schema"
        return "schema_parent_provider_mismatch" unless source["provider"] == "supabase" && target["provider"] == "supabase"
      when "release_lineage", "runtime_source_lineage"
        return "lineage_requires_immutable_manifest" unless %w[unproven blocked].include?(edge["status"])
      else
        return "relation_unsupported"
      end
      nil
    end

    def derive_findings(nodes, edges)
      findings = []
      edges.each do |edge|
        next unless edge.is_a?(Hash)
        if edge["status"] == "unproven"
          findings << {"code"=>"lineage_gap","severity"=>"warning","edge_id"=>edge["id"],"relation"=>edge["relation"],"message"=>edge["reason"] || "Relationship has not been proven by immutable evidence."}
        end
      end
      nodes.each do |node|
        next unless node.is_a?(Hash) && node["facts"].is_a?(Hash)
        if node["status"] == "skipped" && node.dig("facts", "skip_reason") == "branch_config"
          findings << {"code"=>"preview_surface_gap","severity"=>"warning","node_id"=>node["id"],"message"=>"This Preview project skipped the exact branch because of branch_config."}
        end
        Array(node.dig("facts", "risk_flags")).each do |flag|
          findings << {"code"=>flag,"severity"=>"high","node_id"=>node["id"],"message"=>"Schema observation contains a declared risk flag; review its underlying evidence."}
        end
        if node["resource_type"] == "edge_function" && node.dig("facts", "verify_jwt") == false
          findings << {"code"=>"edge_function_auth_posture_review","severity"=>"warning","node_id"=>node["id"],"message"=>"verify_jwt=false is a configuration fact; verify compensating ingress authentication and abuse controls."}
        end
      end
      findings.uniq { |f| [f["code"], f["node_id"], f["edge_id"]] }
    end

    def result(valid, errors, edge_results, findings)
      {"valid"=>valid,"decision"=>valid ? "correlation_candidate_for_human_review" : "hold",
       "correlation_digest"=>digest({"edges"=>edge_results,"findings"=>findings}),
       "edge_results"=>edge_results,"findings"=>findings,"authority_granted"=>false,
       "execution"=>"not_executed","provider_mutations"=>false,"production_approved"=>false,"errors"=>errors}
    end

    def sensitive?(value)
      case value
      when Hash then value.any? { |key, child| key.match?(SENSITIVE_KEY) || sensitive?(child) }
      when Array then value.any? { |child| sensitive?(child) }
      else false
      end
    end

    def parse_time(value)
      Time.iso8601(value).utc
    rescue ArgumentError, TypeError
      nil
    end

    def integer_or(value, fallback)
      value.is_a?(Integer) ? value : fallback
    end

    def nonblank?(value)
      value.is_a?(String) && !value.strip.empty?
    end
  end
end

if $PROGRAM_NAME == __FILE__
  if ARGV.length != 2 || ARGV[0] != "--verify"
    warn "Usage: ruby scripts/acat-cross-satellite-correlation.rb --verify PATH"
    exit 2
  end
  begin
    graph = JSON.parse(File.read(ARGV[1]))
    output = ACAT::CrossSatelliteCorrelation.evaluate(graph)
    puts JSON.pretty_generate(output)
    exit(output["valid"] ? 0 : 1)
  rescue JSON::ParserError, Errno::ENOENT => error
    warn "correlation_input_error: #{error.class}"
    exit 2
  end
end
