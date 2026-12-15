require "json"
require "yaml"
require "minitest/autorun"

class AcatFederationEvidenceTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SNAPSHOT = File.join(ROOT, "docs/registry/ACAT-3A35-FEDERATED-EVIDENCE-SNAPSHOT.json")
  SCHEMA = File.join(ROOT, "docs/schemas/acat-federation-observation.schema.json")
  def setup; @snapshot = JSON.parse(File.read(SNAPSHOT)); @schema = JSON.parse(File.read(SCHEMA)); end
  def test_snapshot_is_read_only_and_unapproved
    assert_equal "read_only", @snapshot.fetch("execution")
    assert_equal false, @snapshot.fetch("mutations")
    assert_equal false, @snapshot.fetch("production_approval")
  end
  def test_states_keep_tool_availability_separate_from_resource_discovery
    states = @snapshot.fetch("observations").map { |o| [o.fetch("provider"), o.fetch("state")] }
    assert_includes states, ["exa", "tool_available"]
    assert_includes states, ["supabase", "resource_discovered"]
    assert_includes states, ["vercel", "not_found_in_query"]
  end
  def test_pages_preview_and_worker_failure_are_distinct_facts
    observations = @snapshot.fetch("observations")
    pages = observations.find { |o| o["resource"] == "pages_preview:pr65" }
    worker = observations.find { |o| o["resource"] == "worker:kapay-revenue-os-deploy" }
    assert_equal "success", pages.dig("facts", "deployment_status")
    assert_equal "failed", worker.dig("facts", "build_status")
    assert_equal "not_deployed", worker.dig("facts", "deployment_state")
  end
  def test_schema_has_fail_closed_state_vocabulary
    states = @schema.dig("properties", "observations", "items", "properties", "state", "enum")
    assert_includes states, "unknown"
    assert_includes states, "drift"
    assert_includes states, "not_found_in_query"
  end
end
