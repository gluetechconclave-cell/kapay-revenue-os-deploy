# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-federated-runtime-safety-shadow"
class FederatedRuntimeSafetyShadowTest < Minitest::Test
 E=ACAT::FederatedRuntimeSafetyShadow
 def fixture
  {"manifest"=>{"shadow_run_id"=>"shadow-001","kill_switch_active"=>false,"max_attempts"=>3,"retry_budget"=>2,"timeout_ms"=>1000,"max_events"=>20},
   "events"=>[
    {"sequence"=>1,"event_id"=>"evt-1","idempotency_key"=>"key-1","task_id"=>"task-a","event_type"=>"task_started","attempt"=>1},
    {"sequence"=>2,"event_id"=>"evt-2","idempotency_key"=>"key-2","task_id"=>"task-a","event_type"=>"task_succeeded","attempt"=>1,"elapsed_ms"=>250}
   ]}
 end
 def test_valid_trace_is_shadow_only
  r=E.evaluate(fixture);assert_equal "shadow_trace_coherent_for_human_review",r["decision"]
  assert_equal "succeeded",r["task_states"]["task-a"];refute r["authority"]["task_dispatched"]
 end
 def test_deterministic_digest;assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"];end
 def test_duplicate_event_id_quarantines
  x=fixture;x["events"][1]["event_id"]="evt-1";assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_sequence_gap_quarantines
  x=fixture;x["events"][1]["sequence"]=3;assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_start_after_kill_switch_quarantines
  x=fixture;x["events"].unshift({"sequence"=>1,"event_id"=>"kill","idempotency_key"=>"kill-key","event_type"=>"kill_switch_activated"})
  x["events"][1]["sequence"]=2;x["events"][1]["event_id"]="start-after-kill";x["events"][1]["idempotency_key"]="start-key"
  x["events"][2]["sequence"]=3
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_pre_activated_kill_switch_holds
  x=fixture;x["manifest"]["kill_switch_active"]=true
  x["events"]=[{"sequence"=>1,"event_id"=>"kill-1","idempotency_key"=>"kill-key-1","event_type"=>"kill_switch_activated"}]
  assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_retry_requires_scheduled_transition
  x=fixture;x["events"]=[
   {"sequence"=>1,"event_id"=>"evt-1","idempotency_key"=>"key-1","task_id"=>"task-a","event_type"=>"task_started","attempt"=>1},
   {"sequence"=>2,"event_id"=>"evt-2","idempotency_key"=>"key-2","task_id"=>"task-a","event_type"=>"task_failed","attempt"=>1,"elapsed_ms"=>200,"retryable"=>true},
   {"sequence"=>3,"event_id"=>"evt-3","idempotency_key"=>"key-3","task_id"=>"task-a","event_type"=>"task_started","attempt"=>2}
  ]
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_retry_budget_enforced
  x=fixture;x["manifest"]["retry_budget"]=0
  x["events"]=[
   {"sequence"=>1,"event_id"=>"evt-1","idempotency_key"=>"key-1","task_id"=>"task-a","event_type"=>"task_started","attempt"=>1},
   {"sequence"=>2,"event_id"=>"evt-2","idempotency_key"=>"key-2","task_id"=>"task-a","event_type"=>"task_failed","attempt"=>1,"elapsed_ms"=>200,"retryable"=>true},
   {"sequence"=>3,"event_id"=>"evt-3","idempotency_key"=>"key-3","task_id"=>"task-a","event_type"=>"task_retry_scheduled","attempt"=>2}
  ]
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_timeout_must_not_precede_deadline
  x=fixture;x["events"]=[
   {"sequence"=>1,"event_id"=>"evt-1","idempotency_key"=>"key-1","task_id"=>"task-a","event_type"=>"task_started","attempt"=>1},
   {"sequence"=>2,"event_id"=>"evt-2","idempotency_key"=>"key-2","task_id"=>"task-a","event_type"=>"task_timed_out","attempt"=>1,"elapsed_ms"=>500}
  ]
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_duplicate_idempotency_key_quarantines
  x=fixture;x["events"][1]["idempotency_key"]="key-1";assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_cancel_is_terminal
  x=fixture;x["events"]=[
   {"sequence"=>1,"event_id"=>"evt-1","idempotency_key"=>"key-1","task_id"=>"task-a","event_type"=>"task_cancelled","attempt"=>0}
  ]
  assert_equal "shadow_trace_coherent_for_human_review",E.evaluate(x)["decision"]
  assert_equal "cancelled",E.evaluate(x)["task_states"]["task-a"]
 end
 def test_authority_flags_always_false
  a=E.evaluate(fixture)["authority"]
  %w[task_dispatched provider_invoked event_dispatched credentials_accessed memory_written database_written runtime_policy_changed route_changed trust_changed permissions_changed budget_changed production_mutation execution_authorized].each{|k|refute a[k]}
 end

 def test_malformed_manifest_never_crashes
  x=fixture;x["manifest"]["retry_budget"]=nil;x["manifest"]["max_attempts"]=nil;x["manifest"]["timeout_ms"]=nil
  x["events"]=[
   {"sequence"=>1,"event_id"=>"evt-1","idempotency_key"=>"key-1","task_id"=>"task-a","event_type"=>"task_started","attempt"=>1},
   {"sequence"=>2,"event_id"=>"evt-2","idempotency_key"=>"key-2","task_id"=>"task-a","event_type"=>"task_failed","attempt"=>1,"elapsed_ms"=>200,"retryable"=>true}
  ]
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
end
