#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require_relative "acat-cryptographic-attestation"

module ACAT
  module SignedReleaseLineage
    module_function
    def canonical(v)
      case v
      when Hash then v.keys.sort.each_with_object({}) { |k,o| o[k]=canonical(v[k]) }
      when Array then v.map { |x| canonical(x) }
      else v end
    end
    def canonical_json(v); JSON.generate(canonical(v)); end
    def sha256(v); "sha256:#{Digest::SHA256.hexdigest(v)}"; end

    def evaluate(input)
      reasons=[]; quarantine=[]
      manifest=input["manifest"].is_a?(Hash) ? input["manifest"] : {}
      live=input["live_evidence"].is_a?(Hash) ? input["live_evidence"] : {}
      github=live["github"].is_a?(Hash) ? live["github"] : {}
      cf=live["cloudflare"].is_a?(Hash) ? live["cloudflare"] : {}
      sb=live["supabase"].is_a?(Hash) ? live["supabase"] : {}
      source=manifest["source"].is_a?(Hash) ? manifest["source"] : {}
      cm=manifest["cloudflare"].is_a?(Hash) ? manifest["cloudflare"] : {}
      sm=manifest["supabase"].is_a?(Hash) ? manifest["supabase"] : {}
      digest=sha256(canonical_json(manifest))
      ai=input["attestation_input"]
      att=ai.is_a?(Hash) ? ACAT::CryptographicAttestation.evaluate(ai) :
        {"decision"=>"hold","cryptographically_verified_count"=>0,"verified_providers"=>[],
         "reasons"=>["signed_manifest_attestation_missing"],"quarantine_reasons"=>[]}
      if att["decision"]=="quarantine"
        quarantine.concat(att["quarantine_reasons"]||[]); quarantine << "release_manifest_signature_quarantined"
      elsif att["decision"]!="eligible_for_cryptographic_shadow_review"
        reasons << "release_manifest_signature_not_verified"
      end
      payloads=ai.is_a?(Hash)&&ai["evidence"].is_a?(Array) ? ai["evidence"].map{|e|e.is_a?(Hash) ? e["payload"] : nil} : []
      if payloads.empty?
        reasons << "release_manifest_payload_binding_incomplete"
      elsif !payloads.all?{|p|p==manifest}
        quarantine << "signed_payload_does_not_match_release_manifest"
      end
      quarantine << "manifest_source_identity_invalid" if source["repository"].to_s.empty? ||
        source["branch"].to_s.empty? || !source["commit_sha"].to_s.match?(/\A[0-9a-f]{40}\z/)
      quarantine << "github_source_binding_mismatch" unless github["repository"]==source["repository"] &&
        github["branch"]==source["branch"] && github["commit_sha"]==source["commit_sha"]
      ci=github["required_ci"].is_a?(Hash) ? github["required_ci"] : {}
      unless ci["exact_head"]==true && ci["total"].is_a?(Integer) && ci["total"].positive? &&
        ci["completed"]==ci["total"] && ci["successful"]==ci["total"] && ci["failed"]==0 && ci["pending"]==0
        reasons << "exact_head_ci_not_fully_green"
      end
      quarantine << "cloudflare_deployment_binding_mismatch" unless
        cm["project"]==cf["project"] && cm["deployment_id"]==cf["deployment_id"] &&
        cm["deployment_sha"]==cf["deployment_sha"] && cm["deployment_sha"]==source["commit_sha"] &&
        cm["environment"]==cf["environment"] && cf["source_repository"]==source["repository"]
      reasons << "cloudflare_preview_not_successful" unless cf["deployment_status"]=="success"
      reasons << "cloudflare_production_branch_not_main" unless cf["production_branch"]=="main"
      reasons << "cloudflare_environment_not_preview" unless cf["environment"]=="preview"
      reasons << "supabase_project_not_active_healthy" unless sb["project_status"]=="ACTIVE_HEALTHY"
      quarantine << "supabase_project_binding_mismatch" unless sm["project_ref"]==sb["project_ref"]
      expected=sm["migrations"].is_a?(Array) ? sm["migrations"] : []
      applied=sb["applied_migrations"].is_a?(Array) ? sb["applied_migrations"] : []
      ek=expected.map{|m|[m["version"],m["name"]]}.sort
      ak=applied.map{|m|[m["version"],m["name"]]}.sort
      quarantine << "supabase_migration_ledger_mismatch" if expected.empty? || ek!=ak
      expected.each do |m|
        quarantine << "migration_source_identity_missing:#{m["version"]}" if
          m["source_path"].to_s.empty? || !m["git_blob_sha"].to_s.match?(/\A[0-9a-f]{40}\z/)
        src=m["source_sha256"].to_s; run=m["runtime_sha256"].to_s
        if src.empty? || run.empty?
          reasons << "migration_runtime_content_digest_unavailable:#{m["version"]}"
        elsif src!=run
          quarantine << "migration_runtime_content_digest_mismatch:#{m["version"]}"
        end
      end
      expected_f=sm["edge_functions"].is_a?(Array) ? sm["edge_functions"] : []
      live_f=sb["edge_functions"].is_a?(Array) ? sb["edge_functions"] : []
      quarantine << "supabase_edge_function_set_mismatch" if expected_f.empty? || expected_f.length!=live_f.length
      expected_f.each do |e|
        a=live_f.find{|f|f["name"]==e["name"]}
        unless a && a["version"]==e["version"] && a["status"]=="ACTIVE"
          quarantine << "edge_function_identity_or_version_mismatch:#{e["name"]}"; next
        end
        if a["source_exact_match"]!=true || a["live_sha256"].to_s.empty? ||
          a["live_sha256"]!=e["source_sha256"] || a["repo_source_sha256"]!=e["source_sha256"]
          quarantine << "edge_function_source_digest_mismatch:#{e["name"]}"
        end
        reasons << "edge_function_auth_review_pending:#{e["name"]}" unless a["auth_review_status"]=="approved"
      end
      decision=quarantine.any? ? "quarantine" : (reasons.any? ? "hold" : "eligible_for_human_review")
      report={
        "schema"=>"acat.signed-release-lineage-report","version"=>1,"decision"=>decision,
        "manifest_digest"=>digest,"attestation_decision"=>att["decision"],
        "verified_signer_count"=>att["cryptographically_verified_count"],
        "verified_signers"=>att["verified_providers"],"source_commit"=>source["commit_sha"],
        "migration_count"=>expected.length,
        "migration_content_digests_verified"=>expected.all?{|m|!m["source_sha256"].to_s.empty? && m["source_sha256"]==m["runtime_sha256"]},
        "edge_function_count"=>expected_f.length,"reasons"=>reasons.uniq.sort,
        "quarantine_reasons"=>quarantine.uniq.sort,
        "runtime_actions"=>{"provider_calls"=>false,"database_writes"=>false,"migrations_applied"=>false,
          "edge_functions_deployed"=>false,"production_deployed"=>false,"promotion_performed"=>false,
          "authority_transferred"=>false},
        "limitations"=>["human_review_only_no_automatic_promotion",
          "git_blob_sha_is_not_a_runtime_sha256_checksum",
          "supabase_migration_ledger_exposes_version_and_name_but_not_applied_sql_digest",
          "edge_function_source_parity_is_point_in_time",
          "signatures_prove_payload_integrity_not_business_truth",
          "trust_registry_and_revocation_snapshot_require_independent_pins_per_3a40"]
      }
      report["report_digest"]=sha256(canonical_json(report)); report
    end
  end
end

if $PROGRAM_NAME==__FILE__
  input=JSON.parse(File.read(ARGV[0]||"docs/evidence/acat-release-lineage-snapshot-2026-12-15.json"))
  puts JSON.pretty_generate(ACAT::SignedReleaseLineage.evaluate(input))
end
