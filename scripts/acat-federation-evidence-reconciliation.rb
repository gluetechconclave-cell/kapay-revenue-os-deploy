#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACAT
  module FederationEvidenceReconciliation
    SOURCES = %w[task_ledger transactional_outbox runtime_recovery cross_satellite_evaluation].freeze
    module_function

    def reconcile(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      reconciliation_id = required_text(input, "reconciliation_id")
      required_sources = input["required_sources"]
      observations = input["observations"]
      raise ArgumentError, "required_sources must be a non-empty array" unless required_sources.is_a?(Array) && !required_sources.empty?
      raise ArgumentError, "observations must be a non-empty array" unless observations.is_a?(Array) && !observations.empty?
      raise ArgumentError, "unsupported required source" unless (required_sources - SOURCES).empty?
      raise ArgumentError, "duplicate required source" unless required_sources.uniq.length == required_sources.length

      seen = []
      normalized = observations.map do |observation|
        raise ArgumentError, "observation must be an object" unless observation.is_a?(Hash)
        source = required_text(observation, "source")
        raise ArgumentError, "unsupported source #{source}" unless SOURCES.include?(source)
        raise ArgumentError, "duplicate source #{source}" if seen.include?(source)
        seen << source
        task_id = required_text(observation, "task_id")
        correlation_id = required_text(observation, "correlation_id")
        revision = observation["revision"]
        raise ArgumentError, "revision must be a non-negative integer" unless revision.is_a?(Integer) && revision >= 0
        state = required_text(observation, "state")
        digest = required_text(observation, "evidence_digest")
        raise ArgumentError, "invalid evidence digest" unless digest.match?(/\A[a-f0-9]{64}\z/)
        verified = observation["verified"]
        raise ArgumentError, "verified must be boolean" unless [true, false].include?(verified)
        {"source"=>source,"task_id"=>task_id,"correlation_id"=>correlation_id,
         "revision"=>revision,"state"=>state,"evidence_digest"=>digest,"verified"=>verified}
      end

      reasons = []
      missing = required_sources - seen
      reasons << "missing_required_sources" unless missing.empty?
      reasons << "unverified_evidence" if normalized.any? { |o| !o["verified"] }
      reasons << "task_identity_conflict" if normalized.map { |o| o["task_id"] }.uniq.length > 1
      reasons << "correlation_conflict" if normalized.map { |o| o["correlation_id"] }.uniq.length > 1
      reasons << "revision_conflict" if normalized.map { |o| o["revision"] }.uniq.length > 1
      reasons << "state_conflict" if normalized.map { |o| o["state"] }.uniq.length > 1

      decision = if reasons.any? { |r| %w[task_identity_conflict correlation_conflict revision_conflict state_conflict].include?(r) }
        "quarantine"
      elsif reasons.any?
        "hold"
      else
        "coherent"
      end

      report = {
        "schema"=>"acat.federation_evidence_reconciliation",
        "version"=>1,
        "reconciliation_id"=>reconciliation_id,
        "decision"=>decision,
        "reasons"=>reasons,
        "missing_sources"=>missing.sort,
        "observations"=>normalized.sort_by { |o| o["source"] },
        "authority"=>{
          "derived_view_only"=>true,
          "source_of_truth"=>"owning_domain_contracts",
          "automatic_repair"=>false,
          "automatic_retry"=>false,
          "automatic_promotion"=>false
        },
        "execution_boundary"=>{
          "network"=>false,"provider_calls"=>false,"credential_access"=>false,
          "database_writes"=>false,"production_mutations"=>false
        }
      }
      report["report_digest"] = "sha256:" + Digest::SHA256.hexdigest(canonical(report))
      report
    end

    def required_text(hash, key)
      value = hash[key]
      raise ArgumentError, "#{key} must be non-empty text" unless value.is_a?(String) && !value.strip.empty?
      value
    end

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

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::FederationEvidenceReconciliation.reconcile(JSON.parse($stdin.read)))
  rescue StandardError => e
    warn({"error"=>e.class.name,"message"=>e.message}.to_json)
    exit 1
  end
end
