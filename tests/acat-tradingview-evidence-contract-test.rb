# frozen_string_literal: true
require "minitest/autorun"
require "json"
require "yaml"
require_relative "../scripts/acat-tradingview-evidence-contract"

class ACATTradingViewPineStaticContractTest < Minitest::Test
  PINE_PATH = File.expand_path("../integrations/tradingview/acat_market_data_integrity_v1.pine", __dir__)

  def setup
    @pine = File.read(PINE_PATH)
  end

  def test_uses_pine_script_v6
    assert_match(/\A\/\/@version=6\b/, @pine)
  end

  def test_reference_feed_uses_gap_aware_confirmed_prior_bars
    assert_match(/request\.security\s*\(/, @pine)
    assert_match(/barmerge\.gaps_on/, @pine)
    assert_match(/barmerge\.lookahead_on/, @pine)
    assert_match(/barstate\.isconfirmed/, @pine)
    assert_match(/barstate\.isrealtime/, @pine)
    assert_match(/and primaryReady/, @pine)
    assert_match(/syminfo\.prefix != referenceExchange/, @pine)
    assert_match(/syminfo\.ticker == referenceTicker/, @pine)
    assert_match(/str\.tostring\(value, "0\./, @pine)
  end

  def test_alerts_are_disabled_by_default_and_close_only
    assert_match(/input\.bool\(false,\s*"Enable JSON alerts"/, @pine)
    assert_match(/alert\.freq_once_per_bar_close/, @pine)
  end

  def test_script_has_no_execution_or_embedded_endpoint_authority
    refute_match(/strategy\.(entry|order|close|exit)\s*\(/i, @pine)
    refute_match(%r{https?://}i, @pine)
    refute_match(/\b(api[_ -]?key|secret|access[_ -]?token)\b/i, @pine)
  end
end

class ACATTradingViewEvidenceContractTest < Minitest::Test
  FIXTURE_PATH = File.expand_path("fixtures/acat-tradingview-market-evidence-valid.json", __dir__)
  SCHEMA_PATH = File.expand_path("../docs/schemas/acat-tradingview-market-evidence.schema.json", __dir__)

  def fixture
    JSON.parse(File.read(FIXTURE_PATH))
  end

  def evaluate(payload)
    ACATTradingViewEvidenceContract.evaluate(payload)
  end

  def test_valid_independent_confirmed_evidence_is_accepted_without_authority
    result = evaluate(fixture)
    assert_equal "accept", result["decision"]
    assert_equal false, result["execution_authority"]
    assert_equal "not_verified", result["source_authentication"]
  end

  def test_missing_reference_values_hold_instead_of_being_reused
    payload = fixture
    payload["reference"].merge!(
      "bar_open_time_ms" => nil, "bar_close_time_ms" => nil,
      "open" => nil, "high" => nil, "low" => nil, "close" => nil, "volume" => nil
    )
    payload["checks"].merge!(
      "timestamp_aligned" => false, "reference_ohlc_valid" => false,
      "max_ohlc_deviation_bps" => nil, "status" => "reference_missing"
    )
    assert_equal "hold", evaluate(payload)["decision"]
  end

  def test_timestamp_mismatch_holds
    payload = fixture
    payload["reference"]["bar_open_time_ms"] += 60_000
    payload["checks"]["timestamp_aligned"] = false
    payload["checks"]["status"] = "timestamp_mismatch"
    assert_equal "hold", evaluate(payload)["decision"]
  end

  def test_invalid_reference_ohlc_is_quarantined
    payload = fixture
    payload["reference"]["high"] = 98.0
    payload["checks"]["reference_ohlc_valid"] = false
    payload["checks"]["status"] = "reference_ohlc_invalid"
    result = evaluate(payload)
    assert_equal "quarantine", result["decision"]
    assert_equal "invalid_reference_market_data", result["reasons"].first
  end

  def test_divergence_above_tolerance_holds
    payload = fixture
    payload["reference"]["high"] = 103.0
    payload["checks"]["max_ohlc_deviation_bps"] = 1.0 / 101.0 * 10_000.0
    payload["checks"]["status"] = "price_divergence"
    assert_equal "hold", evaluate(payload)["decision"]
  end

  def test_divergence_exactly_at_tolerance_is_accepted
    payload = fixture
    payload["reference"]["high"] = 102.1515
    payload["checks"]["max_ohlc_deviation_bps"] = 15.0
    payload["checks"]["status"] = "within_tolerance"
    assert_equal "accept", evaluate(payload)["decision"]
  end

  def test_same_source_cannot_count_as_independent_corroboration
    payload = fixture
    payload["reference"]["source_id"] = "BINANCE:ETHUSDT"
    payload["reference"]["symbol"] = "ETHUSDT"
    payload["checks"]["status"] = "sources_not_independent"
    payload["event_id"] = [
      payload["primary"]["source_id"], payload["timeframe"],
      payload["primary"]["bar_open_time_ms"], payload["reference"]["source_id"]
    ].join(":")
    assert_equal "hold", evaluate(payload)["decision"]
  end

  def test_different_symbols_are_not_compared
    payload = fixture
    payload["reference"]["source_id"] = "OKX:ETHUSDT"
    payload["reference"]["symbol"] = "ETHUSDT"
    payload["checks"]["status"] = "symbol_mismatch"
    payload["event_id"] = [
      payload["primary"]["source_id"], payload["timeframe"],
      payload["primary"]["bar_open_time_ms"], payload["reference"]["source_id"]
    ].join(":")
    assert_equal "hold", evaluate(payload)["decision"]
  end

  def test_malformed_numeric_values_are_quarantined
    payload = fixture
    payload["primary"]["close"] = "NaN"
    assert_equal "quarantine", evaluate(payload)["decision"]
  end

  def test_execution_authority_is_always_denied
    payload = fixture
    payload["execution_authority"] = true
    assert_equal "quarantine", evaluate(payload)["decision"]
  end

  def test_event_identity_mismatch_is_quarantined
    payload = fixture
    payload["event_id"] = "forged-event-id"
    assert_equal "quarantine", evaluate(payload)["decision"]
  end

  def test_nonpositive_bar_duration_is_quarantined
    payload = fixture
    payload["primary"]["bar_close_time_ms"] = payload["primary"]["bar_open_time_ms"]
    payload["reference"]["bar_close_time_ms"] = payload["reference"]["bar_open_time_ms"]
    payload["observed_at_ms"] = payload["primary"]["bar_close_time_ms"] + 1
    assert_equal "quarantine", evaluate(payload)["decision"]
  end

  def test_observation_before_bar_close_is_quarantined
    payload = fixture
    payload["observed_at_ms"] = payload["primary"]["bar_close_time_ms"] - 1
    assert_equal "quarantine", evaluate(payload)["decision"]
  end

  def test_schema_is_strict_and_versioned
    schema = JSON.parse(File.read(SCHEMA_PATH))
    assert_equal "acat.tradingview.market-evidence", schema["properties"]["schema"]["const"]
    assert_equal false, schema["additionalProperties"]
  end
  def test_registry_records_unconnected_secondary_only_integration
    registry = File.read(File.expand_path("../docs/ACAT-INTEGRATION-REGISTRY.v1.yaml", __dir__))
    integrations = registry.split("integrations:\n", 2).last.split("\nevent_contract:", 2).first
    entry_start = integrations.index("  - id: research.tradingview_pine\n")
    refute_nil entry_start
    entry = integrations[entry_start..]
    assert_match(/^    status: discovered$/, entry)
    assert_includes entry, "untrusted_secondary_evidence_only"
    assert_includes entry, "no_TradingView_account_alert_or_webhook_receiver_connection_confirmed"
  end

  def test_operator_notes_block_alert_activation_without_receiver
    notes = File.read(File.expand_path("../docs/ACAT-TRADINGVIEW-PINE-EVIDENCE.md", __dir__))
    assert_match(/Pine Editor.*compile/i, notes)
    assert_match(/receiver.*not connected/i, notes)
    assert_match(/alerts are disabled by default/i, notes)
  end

  def test_workflow_parses_schema_and_fixture
    workflow = File.read(File.expand_path("../.github/workflows/acat-tradingview-evidence.yml", __dir__))
    assert_match(/JSON\.parse/, workflow)
    assert_match(/acat-tradingview-market-evidence\.schema\.json/, workflow)
    parsed_workflow = YAML.safe_load(workflow, aliases: true)
    assert_equal "ACAT TradingView Pine Evidence", parsed_workflow["name"]
  end

  def test_agi_competency_charter_covers_pine_evidence_roles_and_boundaries
    charter = File.read(File.expand_path("../docs/ACAT-TRADINGVIEW-AGI-COMPETENCY.md", __dir__))
    %w[pine_script_engineer market_data_integrity_auditor feature_parity_analyst evidence_provenance_auditor evidence_fusion_orchestrator risk_boundary_guardian integration_ci_gatekeeper].each do |role|
      assert_includes charter, role
    end
    assert_includes charter, "execution_authority=false"
    assert_includes charter, "human_review_required"
  end

  def test_evolution_core_references_pine_competency_contract
    architecture = File.read(File.expand_path("../docs/ACAT-EVOLUTION-CORE-INTEGRATION-ARCHITECTURE.md", __dir__))
    assert_match(/ACAT 3A\.41.*TradingView Pine/i, architecture)
    assert_includes architecture, "ACAT-TRADINGVIEW-AGI-COMPETENCY.md"
  end

end
