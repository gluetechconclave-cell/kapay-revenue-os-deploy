# frozen_string_literal: true
require "minitest/autorun"
require "time"
require_relative "../scripts/acat-federated-task-ledger-verifier"

class ACFederatedTaskLedgerVerifierTest < Minitest::Test
  def events(types = %w[received validated planned approval_pending approved])
    previous = nil
    types.each_with_index.map do |type, i|
      event = {"task_id"=>"task-00001","correlation_id"=>"corr-0001","idempotency_key"=>"idem-0001",
        "task_digest"=>"a"*64,"event_id"=>"event-#{i+1}","sequence"=>i+1,"event_type"=>type,
        "occurred_at"=>Time.utc(2026,12,15,3,0,i).iso8601,"actor_class"=>"validator",
        "previous_event_digest"=>previous,"evidence_ref"=>"evidence://fixture/#{i+1}"}
      event["event_digest"] = ACAT::FederatedTaskLedger.digest(event)
      previous = event["event_digest"]
      event
    end
  end

  def verify(list = events)
    ACAT::FederatedTaskLedger.verify(list, now: Time.utc(2026,12,15,4))
  end

  def test_valid_chain; assert verify["valid"]; end
  def test_duplicate_id; e=events; e[1]["event_id"]=e[0]["event_id"]; refute verify(e)["valid"]; end
  def test_sequence_gap; e=events; e[1]["sequence"]=8; refute verify(e)["valid"]; end
  def test_broken_link; e=events; e[1]["previous_event_digest"]="f"*64; refute verify(e)["valid"]; end
  def test_tampering; e=events; e[1]["evidence_ref"]="evidence://tampered"; refute verify(e)["valid"]; end
  def test_task_drift; e=events; e[1]["task_digest"]="b"*64; refute verify(e)["valid"]; end
  def test_illegal_transition; refute verify(events(%w[received dispatched]))["valid"]; end
  def test_terminal_reopen; refute verify(events(%w[received validated planned approval_pending rejected received]))["valid"]; end
  def test_future_event; e=events; e[1]["occurred_at"]="2027-01-01T00:00:00Z"; refute verify(e)["valid"]; end
  def test_report_is_non_executing
    r=verify
    assert_equal "not_executed", r["execution"]
    refute r["provider_mutations"]
  end
end
