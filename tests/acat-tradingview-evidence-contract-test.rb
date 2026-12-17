# frozen_string_literal: true
require "minitest/autorun"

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
