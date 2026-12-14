# frozen_string_literal: true

require "minitest/autorun"
require_relative "../scripts/acat-event-observer"

class ACATEventObserverTest < Minitest::Test
  REPO = "gluetechconclave-cell/kapay-revenue-os-deploy"
  TIME = "2026-12-14T08:00:00Z"
  SHA = "a" * 40

  def workflow_payload
    {
      "repository" => { "full_name" => REPO },
      "workflow_run" => {
        "id" => 123, "name" => "ACAT integration registry validation",
        "status" => "completed", "conclusion" => "success",
        "head_sha" => SHA, "head_branch" => "feature/acat-3a16",
        "event" => "pull_request", "run_attempt" => 1, "completed_at" => TIME,
        "pull_requests" => [{ "title" => "private data must not leak" }],
        "token" => "never persist this"
      }
    }
  end

  def test_normalizes_workflow_run_without_raw_payload
    result = ACAT::EventObserver.build(event_name: "workflow_run", expected_repository: REPO, payload: workflow_payload, observed_at: TIME)
    assert_equal "workflow_run", result["kind"]
    assert_equal "success", result["state"]
    assert_equal SHA, result.dig("facts", "head_sha")
    assert_equal TIME, result.dig("facts", "source_timestamp")
    refute result.key?("token")
    refute result.key?("pull_requests")
    assert_equal false, result.dig("execution", "raw_payload_retained")
  end

  def test_event_id_is_deterministic_for_same_event
    a = ACAT::EventObserver.build(event_name: "workflow_run", expected_repository: REPO, payload: workflow_payload, observed_at: TIME)
    b = ACAT::EventObserver.build(event_name: "workflow_run", expected_repository: REPO, payload: workflow_payload, observed_at: "2026-12-14T08:01:00Z")
    assert_equal a["event_id"], b["event_id"]
  end

  def test_normalizes_deployment_status
    payload = {
      "repository" => { "full_name" => REPO },
      "deployment" => {
        "id" => 88, "environment" => "Preview", "production_environment" => false,
        "transient_environment" => true, "ref" => "feature/acat-3a16", "sha" => SHA,
        "payload" => { "secret" => "discard" }
      },
      "deployment_status" => { "id" => 99, "state" => "success", "created_at" => TIME, "environment_url" => "https://private.invalid" }
    }
    result = ACAT::EventObserver.build(event_name: "deployment_status", expected_repository: REPO, payload: payload, observed_at: TIME)
    assert_equal "success", result["state"]
    assert_equal "Preview", result.dig("facts", "environment")
    refute result.dig("facts").key?("environment_url")
    refute result.dig("facts").key?("payload")
  end

  def test_normalizes_check_run
    payload = {
      "repository" => { "full_name" => REPO },
      "check_run" => { "id" => 44, "name" => "Cloudflare Pages: kapay-revenue-os", "status" => "completed", "conclusion" => "success", "head_sha" => SHA, "completed_at" => TIME }
    }
    result = ACAT::EventObserver.build(event_name: "check_run", expected_repository: REPO, payload: payload, observed_at: TIME)
    assert_equal "check_run", result["kind"]
    assert_equal "Cloudflare Pages: kapay-revenue-os", result.dig("facts", "check_name")
  end

  def test_rejects_unsupported_event
    error = assert_raises(ACAT::EventObserver::ContractError) do
      ACAT::EventObserver.build(event_name: "pull_request_target", expected_repository: REPO, payload: workflow_payload, observed_at: TIME)
    end
    assert_match(/unsupported event/, error.message)
  end

  def test_rejects_repository_mismatch
    payload = workflow_payload
    payload["repository"]["full_name"] = "attacker/fork"
    assert_raises(ACAT::EventObserver::ContractError) do
      ACAT::EventObserver.build(event_name: "workflow_run", expected_repository: REPO, payload: payload, observed_at: TIME)
    end
  end

  def test_rejects_incomplete_or_noncompleted_workflow
    payload = workflow_payload
    payload["workflow_run"]["status"] = "in_progress"
    assert_raises(ACAT::EventObserver::ContractError) do
      ACAT::EventObserver.build(event_name: "workflow_run", expected_repository: REPO, payload: payload, observed_at: TIME)
    end
  end

  def test_rejects_invalid_commit_sha
    payload = workflow_payload
    payload["workflow_run"]["head_sha"] = "not-a-sha"
    assert_raises(ACAT::EventObserver::ContractError) do
      ACAT::EventObserver.build(event_name: "workflow_run", expected_repository: REPO, payload: payload, observed_at: TIME)
    end
  end

  def test_rejects_nonallowlisted_check_run_to_prevent_event_loops
    payload = {
      "repository" => { "full_name" => REPO },
      "check_run" => { "id" => 45, "name" => "ACAT event observer", "status" => "completed", "conclusion" => "success", "head_sha" => SHA }
    }
    assert_raises(ACAT::EventObserver::ContractError) do
      ACAT::EventObserver.build(event_name: "check_run", expected_repository: REPO, payload: payload, observed_at: TIME)
    end
  end

  def test_rejects_nonallowlisted_workflow
    payload = workflow_payload
    payload["workflow_run"]["name"] = "Untrusted workflow"
    assert_raises(ACAT::EventObserver::ContractError) do
      ACAT::EventObserver.build(event_name: "workflow_run", expected_repository: REPO, payload: payload, observed_at: TIME)
    end
  end

  def test_rejects_future_source_timestamp
    payload = workflow_payload
    payload["workflow_run"]["completed_at"] = "2026-12-14T08:00:01Z"
    assert_raises(ACAT::EventObserver::ContractError) do
      ACAT::EventObserver.build(event_name: "workflow_run", expected_repository: REPO, payload: payload, observed_at: TIME)
    end
  end

  def test_supports_manual_dispatch_without_external_side_effects
    result = ACAT::EventObserver.build(event_name: "workflow_dispatch", expected_repository: REPO, payload: { "repository" => { "full_name" => REPO } }, observed_at: TIME)
    assert_equal "workflow_dispatch", result["kind"]
    assert_equal "requested", result["state"]
    assert_equal false, result.dig("execution", "provider_actions")
  end

end
