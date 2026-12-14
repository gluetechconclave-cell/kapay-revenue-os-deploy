# frozen_string_literal: true
require "json"
require "tmpdir"
require "fileutils"
require "digest"
require_relative "../scripts/acat-migration-source-reconciliation"

E = ACAT::MigrationSourceReconciliation

def check(name, condition)
  raise "FAIL #{name}" unless condition
  puts "PASS #{name}"
end

def setup_fixture(root)
  sql = "select 1;\n"
  path = "supabase/migrations/20261214000000_sample.sql"
  full = File.join(root, path)
  FileUtils.mkdir_p(File.dirname(full))
  File.binwrite(full, sql)
  manifest = {
    "database_migration_count" => 1,
    "entries" => [{
      "version" => "20261214000000", "name" => "sample", "path" => path,
      "sha256" => "sha256:#{Digest::SHA256.hexdigest(sql)}",
      "sql_bytes" => sql.bytesize, "source_status" => "restored_from_migration_ledger"
    }]
  }
  [manifest, full]
end

Dir.mktmpdir("acat-3a33") do |root|
  manifest, file = setup_fixture(root)
  good = E.evaluate(manifest, root: root)
  check("exact source digest verifies", good["decision"] == "verified" && good["verified_count"] == 1)
  check("recovery provenance counted", good["restored_count"] == 1)
  check("no migration apply authority", good.dig("authority", "migration_application_authorized") == false)
  check("no database writes", good.dig("execution_boundary", "database_writes") == false)
  check("deterministic report digest", good["report_digest"] == E.evaluate(manifest, root: root)["report_digest"])

  File.binwrite(file, "select 2;\n")
  check("tampered SQL holds", E.evaluate(manifest, root: root)["decision"] == "hold")
  File.delete(file)
  check("missing source holds", E.evaluate(manifest, root: root)["reasons"].any? { |r| r.include?("source_file_missing") })

  manifest, = setup_fixture(root)
  manifest["entries"] << manifest["entries"].first.dup
  manifest["database_migration_count"] = 2
  check("duplicate version and path hold", E.evaluate(manifest, root: root)["decision"] == "hold")

  manifest, = setup_fixture(root)
  manifest["entries"][0]["path"] = "../outside.sql"
  check("path traversal rejected", E.evaluate(manifest, root: root)["decision"] == "hold")

  manifest, = setup_fixture(root)
  manifest["entries"][0]["sql_bytes"] += 1
  check("byte length mismatch holds", E.evaluate(manifest, root: root)["decision"] == "hold")

  manifest, = setup_fixture(root)
  manifest["database_migration_count"] = 2
  check("ledger count mismatch holds", E.evaluate(manifest, root: root)["decision"] == "hold")
end

puts "10 tests, 10 assertions"
