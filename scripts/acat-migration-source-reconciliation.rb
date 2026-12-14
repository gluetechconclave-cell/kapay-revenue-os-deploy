#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACAT
  module MigrationSourceReconciliation
    module_function

    def evaluate(manifest, root: Dir.pwd)
      entries = Array(manifest["entries"])
      reasons = []
      versions = entries.map { |entry| entry["version"].to_s }
      paths = entries.map { |entry| entry["path"].to_s }
      reasons << "duplicate_migration_version" unless versions.uniq.length == versions.length
      reasons << "duplicate_migration_path" unless paths.uniq.length == paths.length
      reasons << "database_migration_count_mismatch" unless entries.length == manifest["database_migration_count"]

      results = entries.map do |entry|
        version = entry["version"].to_s
        name = entry["name"].to_s
        path = entry["path"].to_s
        expected_path = "supabase/migrations/#{version}_#{name}.sql"
        item_reasons = []
        item_reasons << "invalid_source_path" unless path == expected_path && !path.start_with?("/") && !path.split("/").include?("..")
        full_path = File.join(root, path)
        actual_sha = nil
        actual_bytes = nil
        if item_reasons.empty? && !File.file?(full_path)
          item_reasons << "source_file_missing"
        elsif item_reasons.empty?
          bytes = File.binread(full_path)
          actual_sha = "sha256:#{Digest::SHA256.hexdigest(bytes)}"
          actual_bytes = bytes.bytesize
        end

        if entry["source_status"] == "restored_from_migration_ledger"
          item_reasons << "restored_source_digest_mismatch" if actual_sha && actual_sha != entry["sha256"]
          item_reasons << "restored_source_byte_length_mismatch" if actual_bytes && actual_bytes != entry["sql_bytes"]
        elsif entry["source_status"] == "existing_repository_source_unverified"
          item_reasons << "legacy_source_requires_manual_reconciliation"
        else
          item_reasons << "unknown_source_status"
        end

        reasons.concat(item_reasons.map { |reason| "#{version}:#{reason}" })
        {
          "version" => version, "path" => path, "source_status" => entry["source_status"],
          "expected_ledger_sha256" => entry["sha256"], "actual_repository_sha256" => actual_sha,
          "expected_ledger_bytes" => entry["sql_bytes"], "actual_repository_bytes" => actual_bytes,
          "review_status" => entry["review_status"], "verified" => item_reasons.empty?,
          "reasons" => item_reasons
        }
      end

      restored = entries.select { |entry| entry["source_status"] == "restored_from_migration_ledger" }
      legacy = entries.select { |entry| entry["source_status"] == "existing_repository_source_unverified" }
      report = {
        "schema" => "acat.migration-source-reconciliation-report",
        "version" => 1,
        "decision" => reasons.empty? ? "verified" : "hold",
        "database_migration_count" => manifest["database_migration_count"],
        "source_count" => entries.length,
        "verified_count" => results.count { |item| item["verified"] },
        "restored_exact_count" => restored.count { |entry| results.any? { |item| item["version"] == entry["version"] && item["verified"] } },
        "legacy_unverified_count" => legacy.length,
        "legacy_content_review_required_count" => legacy.count { |entry| entry["review_status"] == "content_difference_requires_review" },
        "results" => results,
        "reasons" => reasons.sort,
        "execution_boundary" => {
          "database_reads" => false, "database_writes" => false, "migration_apply" => false,
          "network" => false, "provider_calls" => false, "production_mutations" => false
        },
        "authority" => { "source_recovery_verification_only" => true, "migration_application_authorized" => false, "human_review_required" => true }
      }
      report["report_digest"] = "sha256:#{Digest::SHA256.hexdigest(JSON.generate(deep_sort(report)))}"
      report
    end

    def deep_sort(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |key, out| out[key] = deep_sort(value[key]) }
      when Array then value.map { |item| deep_sort(item) }
      else value
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  manifest_path = ARGV[0] || "docs/evidence/ACAT-3A33-MIGRATION-SOURCE-PROVENANCE.json"
  puts JSON.pretty_generate(ACAT::MigrationSourceReconciliation.evaluate(JSON.parse(File.read(manifest_path))))
end
