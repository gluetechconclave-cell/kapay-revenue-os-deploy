# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-cross-system-drift-reconciler"
class ACATCrossSystemDriftReconcilerTest < Minitest::Test
  NOW="2026-12-14T12:00:00Z"
  def obs(p,r,f,status="observed",time="2026-12-14T11:55:00Z")
    {"provider"=>p,"resource"=>r,"source_request_id"=>"req-#{p}-#{r}","observed_at"=>time,"status"=>status,"facts"=>f}
  end
  def snapshot
    {"observations"=>[
      obs("github","repository",{"head_sha"=>"abc123","migration_files"=>["001","002"]}),
      obs("github","workflow_run",{"head_sha"=>"abc123","conclusion"=>"success"}),
      obs("github","artifact",{"source_sha"=>"abc123","artifact_digest"=>"sha256:artifact"}),
      obs("cloudflare","deployment",{"source_sha"=>"abc123","artifact_digest"=>"sha256:artifact"}),
      obs("supabase","migrations",{"applied_migration_ids"=>["001","002"],"schema_digest"=>"sha256:schema"})]}
  end
  def report(s=snapshot,age=3600); ACAT::CrossSystemDriftReconciler.reconcile(snapshot:s,now:NOW,max_age_seconds:age); end
  def test_all_matching_is_synchronized; r=report; assert_equal "synchronized",r["overall_state"]; assert_equal 5,r["synchronized_count"]; refute r["mutations"]; end
  def test_ci_head_mismatch; s=snapshot;s["observations"][1]["facts"]["head_sha"]="different";assert_equal "drift",report(s)["findings"][0]["state"];end
  def test_artifact_digest_mismatch; s=snapshot;s["observations"][3]["facts"]["artifact_digest"]="sha256:other";assert_equal "drift",report(s)["findings"][2]["state"];end
  def test_deployment_source_mismatch; s=snapshot;s["observations"][3]["facts"]["source_sha"]="old";assert_equal "drift",report(s)["findings"][3]["state"];end
  def test_orphaned_applied_migration; s=snapshot;s["observations"][4]["facts"]["applied_migration_ids"]<< "003";f=report(s)["findings"][4];assert_equal "drift",f["state"];assert_equal ["003"],f["untracked_applied_migrations"];end
  def test_missing_evidence_is_unknown; s=snapshot;s["observations"].pop;assert_equal "unknown",report(s)["findings"][4]["state"];assert_equal "unknown",report(s)["overall_state"];end
  def test_unavailable_is_unknown; s=snapshot;s["observations"][3]["status"]="unavailable";assert_equal "unknown",report(s)["findings"][2]["state"];end
  def test_stale_is_unknown; s=snapshot;s["observations"][0]["observed_at"]="2026-12-14T10:00:00Z";assert_equal "unknown",report(s)["findings"][0]["state"];end
  def test_future_timestamp_rejected; s=snapshot;s["observations"][0]["observed_at"]="2026-12-14T13:00:00Z";assert_raises(ACAT::CrossSystemDriftReconciler::ContractError){report(s)};end
  def test_duplicate_resource_rejected; s=snapshot;s["observations"]<<s["observations"][0];assert_raises(ACAT::CrossSystemDriftReconciler::ContractError){report(s)};end
  def test_secret_fact_rejected; s=snapshot;s["observations"][0]["facts"]["api_token"]="secret";assert_raises(ACAT::CrossSystemDriftReconciler::ContractError){report(s)};end
  def test_unknown_provider_rejected; s=snapshot;s["observations"][0]["provider"]="unknown";assert_raises(ACAT::CrossSystemDriftReconciler::ContractError){report(s)};end
  def test_execution_never_runs; assert_equal "not_executed",report["execution"];end
end
