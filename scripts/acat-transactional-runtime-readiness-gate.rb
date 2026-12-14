#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"; require "digest"
module ACAT
 module RuntimeReadinessGate
  module_function
  def canonical(v);case v;when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])};when Array then v.map{|x|canonical(x)};else v;end;end
  def sha(s);"sha256:#{Digest::SHA256.hexdigest(s)}";end
  def evaluate(input)
   reasons=[];warnings=[]
   raw_repo=Array(input["repository_migration_versions"]);raw_db=Array(input["database_migration_versions"])
   repo=raw_repo.map(&:to_s).uniq.sort;db=raw_db.map(&:to_s).uniq.sort
   reasons<<"duplicate_repository_migration_version" if repo.length!=raw_repo.length
   reasons<<"duplicate_database_migration_version" if db.length!=raw_db.length
   missing=db-repo;unapplied=repo-db
   reasons<<"database_migrations_missing_from_repository" unless missing.empty?
   warnings<<"repository_migrations_not_applied" unless unapplied.empty?
   findings=Array(input["private_rls_findings"]);unsafe=findings.select{|f|f["rls_enabled"]==true&&Array(f["policy_names"]).empty?}
   unsafe.each{|f|reasons<<"private_rls_without_policy:#{f["schema"]}.#{f["table"]}"}
   reasons<<"migration_ledger_not_verified" unless input["migration_ledger_verified"]==true
   reasons<<"3a31_evidence_not_passed" unless input["stage_3a31_evidence"]=="passed"
   reasons<<"transactional_write_path_not_atomic" unless input["known_non_atomic_write_paths"]==0
   %w[runtime_schema_reviewed rls_matrix_reviewed isolated_shadow_approval independent_kill_switch_verified budget_ceiling_defined retention_policy_defined].each{|k|reasons<<"#{k}_required" unless input[k]==true}
   decision=reasons.empty? ? "eligible_for_isolated_shadow_design_review" : "hold"
   report={"schema"=>"acat.transactional_runtime_readiness","version"=>1,"decision"=>decision,
    "migration_reconciliation"=>{"repository_count"=>repo.length,"database_count"=>db.length,"missing_repository_versions"=>missing,"unapplied_repository_versions"=>unapplied,"parity"=>missing.empty?},
    "private_rls_findings"=>{"input_count"=>findings.length,"unsafe_count"=>unsafe.length,"unsafe_objects"=>unsafe.map{|f|"#{f["schema"]}.#{f["table"]}"}.sort},
    "readiness"=>{"migration_ledger_verified"=>input["migration_ledger_verified"]==true,"stage_3a31_evidence"=>input["stage_3a31_evidence"],"known_non_atomic_write_paths"=>input["known_non_atomic_write_paths"],"runtime_schema_reviewed"=>input["runtime_schema_reviewed"]==true,"rls_matrix_reviewed"=>input["rls_matrix_reviewed"]==true,"isolated_shadow_approval"=>input["isolated_shadow_approval"]==true,"independent_kill_switch_verified"=>input["independent_kill_switch_verified"]==true,"budget_ceiling_defined"=>input["budget_ceiling_defined"]==true,"retention_policy_defined"=>input["retention_policy_defined"]==true},
    "reasons"=>reasons,"warnings"=>warnings,"execution_boundary"=>{"database_ddl"=>false,"database_dml"=>false,"migration_apply"=>false,"event_dispatch"=>false,"provider_calls"=>false,"network"=>false,"production_mutations"=>false},
    "authority"=>{"design_review_only"=>true,"isolated_shadow_activation"=>false,"human_approval_required"=>true,"automatic_remediation"=>false}}
   report["report_digest"]=sha(JSON.generate(canonical(report)));report
  end
 end
end
if $PROGRAM_NAME==__FILE__;puts JSON.pretty_generate(ACAT::RuntimeReadinessGate.evaluate(JSON.parse(STDIN.read)));end
