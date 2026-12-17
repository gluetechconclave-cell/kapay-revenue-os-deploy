# frozen_string_literal: true

module ACATTradingViewEvidenceContract
  module_function

  TOP_LEVEL_KEYS = %w[
    schema version producer producer_version event_id trust_level execution_authority
    bar_confirmed bar_confirmation observed_at_ms timeframe primary reference checks
  ].freeze
  MARKET_KEYS = %w[
    source_id symbol bar_open_time_ms bar_close_time_ms open high low close volume
  ].freeze
  CHECK_KEYS = %w[
    timestamp_aligned primary_ohlc_valid reference_ohlc_valid
    max_ohlc_deviation_bps max_price_deviation_bps status
  ].freeze
  STATUSES = %w[
    primary_missing reference_missing primary_ohlc_invalid reference_ohlc_invalid
    timestamp_mismatch sources_not_independent symbol_mismatch deviation_unavailable
    price_divergence within_tolerance
  ].freeze
  EPSILON_BPS = 1e-7

  def evaluate(input)
    return result("quarantine", "invalid_event_object") unless input.is_a?(Hash)
    return result("quarantine", "unexpected_top_level_fields") unless (input.keys - TOP_LEVEL_KEYS).empty?
    return result("quarantine", "missing_top_level_fields") unless (TOP_LEVEL_KEYS - input.keys).empty?
    return result("quarantine", "unsupported_schema") unless input["schema"] == "acat.tradingview.market-evidence" && input["version"] == 1
    return result("quarantine", "unsupported_producer") unless input["producer"] == "tradingview_pine"
    return result("quarantine", "unsupported_producer_version") unless input["producer_version"] == "1.0.0"
    return result("quarantine", "untrusted_source_boundary_violation") unless input["trust_level"] == "untrusted_external_feed"
    return result("quarantine", "execution_authority_must_be_false") unless input["execution_authority"] == false
    return result("quarantine", "bar_must_be_confirmed") unless input["bar_confirmed"] == true && input["bar_confirmation"] == "prior_closed_bar"

    timeframe = input["timeframe"]
    observed_at = input["observed_at_ms"]
    return result("quarantine", "invalid_timeframe") unless nonempty_string?(timeframe)
    return result("quarantine", "invalid_observed_at") unless positive_integer?(observed_at)

    primary = input["primary"]
    reference = input["reference"]
    checks = input["checks"]
    return result("quarantine", "invalid_market_objects") unless primary.is_a?(Hash) && reference.is_a?(Hash)
    return result("quarantine", "invalid_market_fields") unless (MARKET_KEYS - primary.keys).empty? && (MARKET_KEYS - reference.keys).empty?
    return result("quarantine", "unexpected_market_fields") unless (primary.keys - MARKET_KEYS).empty? && (reference.keys - MARKET_KEYS).empty?
    return result("quarantine", "invalid_checks_object") unless checks.is_a?(Hash)
    return result("quarantine", "invalid_check_fields") unless (CHECK_KEYS - checks.keys).empty? && (checks.keys - CHECK_KEYS).empty?
    return result("quarantine", "invalid_status") unless STATUSES.include?(checks["status"])

    return result("quarantine", "invalid_source_identity") unless nonempty_string?(primary["source_id"]) && nonempty_string?(primary["symbol"]) && nonempty_string?(reference["source_id"]) && nonempty_string?(reference["symbol"])
    return result("quarantine", "invalid_primary_market_data") unless valid_market_record?(primary, nullable: false)
    return result("quarantine", "invalid_primary_ohlc_flag") unless checks["primary_ohlc_valid"] == true
    return result("quarantine", "observation_before_bar_close") if observed_at < primary["bar_close_time_ms"]

    expected_event_id = [
      primary["source_id"], timeframe, primary["bar_open_time_ms"], reference["source_id"]
    ].join(":")
    return result("quarantine", "event_identity_mismatch") unless input["event_id"] == expected_event_id

    reference_missing = %w[bar_open_time_ms bar_close_time_ms open high low close volume].any? do |key|
      reference[key].nil?
    end
    if reference_missing
      consistent = checks["reference_ohlc_valid"] == false &&
        checks["timestamp_aligned"] == false &&
        checks["max_ohlc_deviation_bps"].nil? &&
        checks["status"] == "reference_missing"
      return result("quarantine", "reference_missing_flags_inconsistent") unless consistent
      return result("hold", "reference_missing")
    end

    return result("quarantine", "invalid_reference_market_data") unless valid_market_record?(reference, nullable: false)
    return result("quarantine", "reference_ohlc_flag_mismatch") unless checks["reference_ohlc_valid"] == true

    timestamp_aligned = primary["bar_open_time_ms"] == reference["bar_open_time_ms"] &&
      primary["bar_close_time_ms"] == reference["bar_close_time_ms"]
    return result("quarantine", "timestamp_flag_mismatch") unless checks["timestamp_aligned"] == timestamp_aligned
    unless timestamp_aligned
      return result("quarantine", "timestamp_status_mismatch") unless checks["status"] == "timestamp_mismatch"
      return result("hold", "timestamp_mismatch")
    end

    primary_exchange = primary["source_id"].split(":", 2).first
    reference_exchange = reference["source_id"].split(":", 2).first
    if primary_exchange == reference_exchange
      return result("quarantine", "source_independence_status_mismatch") unless checks["status"] == "sources_not_independent"
      return result("hold", "sources_not_independent")
    end

    if primary["symbol"] != reference["symbol"]
      return result("quarantine", "symbol_status_mismatch") unless checks["status"] == "symbol_mismatch"
      return result("hold", "symbol_mismatch")
    end

    deviation = max_ohlc_deviation_bps(primary, reference)
    reported_deviation = checks["max_ohlc_deviation_bps"]
    tolerance = checks["max_price_deviation_bps"]
    return result("quarantine", "invalid_reported_deviation") unless finite_number?(reported_deviation) && reported_deviation >= 0
    return result("quarantine", "invalid_deviation_tolerance") unless finite_number?(tolerance) && tolerance >= 0
    return result("quarantine", "reported_deviation_mismatch") if (reported_deviation - deviation).abs > EPSILON_BPS

    expected_status = deviation > tolerance + EPSILON_BPS ? "price_divergence" : "within_tolerance"
    return result("quarantine", "deviation_status_mismatch") unless checks["status"] == expected_status

    expected_status == "within_tolerance" ? result("accept", "corroborating_evidence_only") : result("hold", "price_divergence")
  rescue StandardError
    result("quarantine", "validator_exception")
  end

  def valid_market_record?(record, nullable:)
    return false unless positive_integer?(record["bar_open_time_ms"]) && positive_integer?(record["bar_close_time_ms"])
    return false unless record["bar_close_time_ms"] > record["bar_open_time_ms"]
    numeric_fields = %w[open high low close volume]
    values = numeric_fields.map { |key| record[key] }
    return false if nullable && values.any?(&:nil?)
    return false unless values.all? { |value| finite_number?(value) }
    valid_ohlc?(record)
  end

  def valid_ohlc?(record)
    open = record["open"]
    high = record["high"]
    low = record["low"]
    close = record["close"]
    volume = record["volume"]
    [open, high, low, close, volume].all? { |value| finite_number?(value) } &&
      open.positive? && close.positive? && volume >= 0 &&
      high >= [open, close].max && low <= [open, close].min && high >= low
  end

  def max_ohlc_deviation_bps(primary, reference)
    difference = %w[open high low close].map do |key|
      (primary[key] - reference[key]).abs
    end.max
    difference / primary["close"] * 10_000.0
  end

  def finite_number?(value)
    value.is_a?(Numeric) && value.to_f.finite?
  end

  def positive_integer?(value)
    value.is_a?(Integer) && value.positive?
  end

  def nonempty_string?(value)
    value.is_a?(String) && !value.strip.empty?
  end

  def result(decision, reason)
    {
      "decision" => decision,
      "reasons" => [reason],
      "source_authentication" => "not_verified",
      "trust_level" => "untrusted_external_feed",
      "execution_authority" => false
    }
  end
end
