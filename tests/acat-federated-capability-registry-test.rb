require "json"
require "yaml"
require "minitest/autorun"

class AcatFederatedCapabilityRegistryTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  REGISTRY = File.join(ROOT, "docs/registry/ACAT-3A34-FEDERATED-EXTERNAL-CAPABILITY-ECOSYSTEM.yaml")
  SCHEMA = File.join(ROOT, "docs/schemas/acat-federated-capability.schema.json")

  def setup
    @registry = YAML.safe_load_file(REGISTRY, permitted_classes: [], aliases: false)
    @schema = JSON.parse(File.read(SCHEMA))
  end

  def test_registry_is_draft_and_non_mutating
    assert_equal "draft_candidate", @registry.fetch("status")
    assert_equal "not_executed", @registry.fetch("execution")
    assert_equal false, @registry.fetch("mutations")
    assert_equal false, @registry.fetch("production_approval")
  end

  def test_provider_ids_are_unique_and_allowlisted
    ids = @registry.fetch("providers").map { |provider| provider.fetch("id") }
    assert_equal ids.uniq, ids
    assert_equal %w[admitad apps_script cloudflare exa n8n posthog rewardful supabase telegram tinyfish vercel], ids.sort
  end

  def test_unconnected_providers_are_not_claimed_as_connected
    @registry.fetch("providers").each { |provider| refute_equal "connected", provider.fetch("connection_status") }
  end

  def test_policy_fails_closed_on_unknown_cost_and_scope
    policy = @registry.fetch("policy")
    assert_equal "deny_unattended", policy.fetch("unknown_cost")
    assert_equal "deny", policy.fetch("unknown_scope")
    assert_equal true, policy.fetch("paid_actions_require_approval")
    assert_equal false, policy.fetch("secrets_in_registry")
  end

  def test_schema_rejects_unknown_properties
    assert_equal false, @schema.fetch("additionalProperties")
    assert_includes @schema.fetch("required"), "side_effects"
    assert_equal %w[execute read write], @schema.fetch("properties").fetch("operation").fetch("enum").sort
  end

  def test_write_and_execute_require_human_approval
    rule = @schema.fetch("allOf").find { |entry| entry.dig("if", "properties", "operation", "enum") == %w[write execute] }
    refute_nil rule
    assert_equal %w[human_required two_person_required], rule.dig("then", "properties", "approval", "enum")
  end
end
