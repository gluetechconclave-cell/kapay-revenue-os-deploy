#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"
module ACAT
  module CognitiveCapabilityGraph
    SOURCES = %w[github cloudflare supabase exa context7 tinyfish posthog vercel binance coingecko].freeze
    STATES = %w[candidate verified stale blocked retired].freeze
    module_function

    def evaluate(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      as_of = text(input, "evaluation_time")
      begin
        evaluation_time = Time.parse(as_of)
      rescue ArgumentError
        raise ArgumentError, "invalid evaluation_time"
      end
      nodes = input["capabilities"]
      evidence = input["evidence"]
      edges = input["dependencies"] || []
      raise ArgumentError, "capabilities must be a non-empty array" unless nodes.is_a?(Array) && !nodes.empty?
      raise ArgumentError, "evidence must be an array" unless evidence.is_a?(Array)
      raise ArgumentError, "dependencies must be an array" unless edges.is_a?(Array)

      ids = nodes.map { |n| text(n, "id") }
      raise ArgumentError, "duplicate capability id" unless ids.uniq.length == ids.length
      evidence_by_id = {}
      evidence.each do |e|
        id = text(e, "id")
        raise ArgumentError, "duplicate evidence id" if evidence_by_id.key?(id)
        source = text(e, "source")
        raise ArgumentError, "unsupported evidence source" unless SOURCES.include?(source)
        digest = text(e, "digest")
        raise ArgumentError, "invalid evidence digest" unless digest.match?(/\A[a-f0-9]{64}\z/)
        raise ArgumentError, "verified must be boolean" unless [true, false].include?(e["verified"])
        evidence_by_id[id] = e
      end

      dependencies = {}
      edges.each do |edge|
        from = text(edge, "capability_id")
        to = text(edge, "requires")
        raise ArgumentError, "dangling dependency" unless ids.include?(from) && ids.include?(to)
        raise ArgumentError, "self dependency" if from == to
        (dependencies[from] ||= []) << to
      end
      dependencies.each_value { |v| raise ArgumentError, "duplicate dependency" unless v.uniq.length == v.length }
      detect_cycle!(ids, dependencies)

      by_id = nodes.to_h { |n| [n["id"], n] }
      memo = {}
      eligible = lambda do |id|
        return memo[id] if memo.key?(id)
        n = by_id.fetch(id)
        refs = n["evidence_ids"]
        raise ArgumentError, "evidence_ids must be an array" unless refs.is_a?(Array)
        raise ArgumentError, "duplicate evidence reference" unless refs.uniq.length == refs.length
        raise ArgumentError, "unsupported capability state" unless STATES.include?(n["status"])
        provenance_ok = !refs.empty? && refs.all? do |ref|
          e = evidence_by_id[ref]
          e && e["verified"] == true && !expired?(e["expires_at"], evaluation_time)
        end
        prereqs_ok = (dependencies[id] || []).all? { |dep| eligible.call(dep) }
        memo[id] = n["status"] == "verified" && provenance_ok && prereqs_ok
      end

      results = nodes.sort_by { |n| n["id"] }.map do |n|
        id = n["id"]
        refs = n["evidence_ids"] || []
        reasons = []
        reasons << "status_not_verified" unless n["status"] == "verified"
        reasons << "missing_provenance" if refs.empty?
        reasons << "unverified_or_missing_evidence" unless !refs.empty? && refs.all? { |ref| evidence_by_id[ref] && evidence_by_id[ref]["verified"] == true }
        reasons << "expired_evidence" if refs.any? { |ref| evidence_by_id[ref] && expired?(evidence_by_id[ref]["expires_at"], evaluation_time) }
        reasons << "ineligible_prerequisite" unless (dependencies[id] || []).all? { |dep| eligible.call(dep) }
        {"capability_id"=>id,"eligible"=>eligible.call(id),"reasons"=>reasons.uniq,"requires"=>(dependencies[id] || []).sort}
      end
      report = {
        "schema"=>"acat.cognitive_capability_graph","version"=>1,"evaluation_time"=>as_of,
        "capabilities"=>results,
        "summary"=>{"total"=>results.length,"eligible"=>results.count { |r| r["eligible"] }},
        "authority"=>{"derived_view_only"=>true,"human_review_required"=>true,"automatic_promotion"=>false,"route_execution"=>false,"authority_transfer"=>false},
        "execution_boundary"=>{"network"=>false,"provider_calls"=>false,"credential_access"=>false,"database_writes"=>false,"production_mutations"=>false}
      }
      report["report_digest"] = "sha256:" + Digest::SHA256.hexdigest(canonical(report))
      report
    end

    def text(obj, key)
      raise ArgumentError, "record must be an object" unless obj.is_a?(Hash)
      v = obj[key]
      raise ArgumentError, "#{key} must be non-empty text" unless v.is_a?(String) && !v.strip.empty?
      v
    end

    def expired?(value, as_of)
      return false if value.nil?
      raise ArgumentError, "expires_at must be ISO-8601 text" unless value.is_a?(String)
      Time.parse(value) < as_of
    rescue ArgumentError
      raise ArgumentError, "invalid expires_at"
    end

    def detect_cycle!(ids, graph)
      visiting = {}
      visited = {}
      walk = lambda do |id|
        raise ArgumentError, "dependency cycle" if visiting[id]
        return if visited[id]
        visiting[id] = true
        (graph[id] || []).each { |dep| walk.call(dep) }
        visiting.delete(id)
        visited[id] = true
      end
      ids.each { |id| walk.call(id) }
    end
    private_class_method :detect_cycle!

    def canonical(value)
      case value
      when Hash then "{" + value.keys.sort.map { |k| JSON.generate(k) + ":" + canonical(value[k]) }.join(",") + "}"
      when Array then "[" + value.map { |v| canonical(v) }.join(",") + "]"
      else JSON.generate(value)
      end
    end
    private_class_method :canonical
  end
end
