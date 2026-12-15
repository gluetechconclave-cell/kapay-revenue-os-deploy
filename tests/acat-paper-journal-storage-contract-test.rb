# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-paper-journal-storage-contract"

class ACATPaperJournalStorageContractTest < Minitest::Test
  E = ACATPaperJournalCheckpointRecovery
  S = ACATPaperJournalStorageContract

  def fixture
    JSON.parse(File.read(File.expand_path("fixtures/acat-paper-journal-valid.json", __dir__)))
  end

  def setup
    @adapter = S::MemoryAdapter.new
    @request = fixture
    @checkpoint = E.evaluate(@request)["checkpoint"]
    @stream = @request["stream_id"]
  end

  def append(events = @request["events"], expected = nil, checkpoint = @checkpoint)
    @adapter.append_batch(stream_id: @stream, expected_checkpoint_digest: expected,
                          events: events, checkpoint: checkpoint)
  end

  def test_atomic_batch_commit_persists_events_and_checkpoint_together
    result = append
    assert_equal "committed", result["decision"]
    snapshot = @adapter.snapshot(@stream)
    assert_equal 3, snapshot["events"].length
    assert_equal @checkpoint, snapshot["checkpoint"]
  end

  def test_exact_retry_is_idempotent
    assert_equal "committed", append["decision"]
    retry_result = append
    assert_equal "idempotent_replay", retry_result["decision"]
    assert_equal 3, @adapter.snapshot(@stream)["events"].length
  end

  def test_stale_checkpoint_compare_and_swap_rejects_new_batch
    assert_equal "committed", append["decision"]
    next_request = fixture
    next_request["events"] = [next_request["events"].last.merge(
      "event_id" => "btc-book-000004", "sequence" => 4, "event_time_ms" => 1730000000400
    )]
    next_request["events"][0]["payload"] = { "symbol" => "BTCUSDT", "bid" => "67403.10", "ask" => "67403.20", "source" => "public_book_ticker" }
    next_request["events"][0]["payload_digest"] = E.digest(next_request["events"][0]["payload"])
    full = fixture["events"] + next_request["events"]
    candidate = E.evaluate({ "schema" => "acat.paper-journal-recovery-request", "version" => 1, "stream_id" => @stream, "events" => full })["checkpoint"]
    result = @adapter.append_batch(stream_id: @stream, expected_checkpoint_digest: "sha256:stale",
                                   events: next_request["events"], checkpoint: candidate)
    assert_equal "conflict", result["decision"]
    assert_equal 3, @adapter.snapshot(@stream)["events"].length
  end

  def test_gap_is_rejected_without_partial_write
    broken = [@request["events"][0], @request["events"][2]]
    report = E.evaluate({ "schema" => "acat.paper-journal-recovery-request", "version" => 1,
                          "stream_id" => @stream, "events" => broken })
    result = @adapter.append_batch(stream_id: @stream, expected_checkpoint_digest: nil,
                                   events: broken, checkpoint: report["checkpoint"])
    assert_equal "hold", result["decision"]
    assert_empty @adapter.snapshot(@stream)["events"]
    assert_nil @adapter.snapshot(@stream)["checkpoint"]
  end

  def test_candidate_checkpoint_tampering_is_quarantined
    bad = @checkpoint.dup
    bad["chain_digest"] = "sha256:" + ("0" * 64)
    result = append(@request["events"], nil, bad)
    assert_equal "quarantine", result["decision"]
    assert_empty @adapter.snapshot(@stream)["events"]
  end

  def test_event_id_collision_is_quarantined
    assert_equal "committed", append["decision"]
    changed = @request["events"][0].dup
    changed["payload"] = { "symbol" => "BTCUSDT", "bid" => "1", "ask" => "2" }
    changed["payload_digest"] = E.digest(changed["payload"])
    result = append([changed], @checkpoint["checkpoint_digest"], @checkpoint)
    assert_equal "quarantine", result["decision"]
    assert_equal 3, @adapter.snapshot(@stream)["events"].length
  end

  def test_concurrent_exact_retries_commit_once
    results = 2.times.map do
      Thread.new { append }
    end.map(&:value)
    assert_equal 1, results.count { |r| r["decision"] == "committed" }
    assert_equal 1, results.count { |r| r["decision"] == "idempotent_replay" }
    assert_equal 3, @adapter.snapshot(@stream)["events"].length
  end

  def test_storage_contract_does_not_enable_live_or_database_authority
    result = append
    assert_equal "committed", result["decision"]
    snapshot = @adapter.snapshot(@stream)
    assert_equal 3, snapshot["events"].length
    refute snapshot.key?("live_mode_enabled")
  end
end
