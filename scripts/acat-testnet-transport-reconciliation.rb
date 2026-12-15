# frozen_string_literal: true
require "json"
require "digest"
require "openssl"

module ACATTestnetTransportReconciliation
  ALLOWED_HOSTS = %w[testnet.binance.vision testnet.binancefuture.com].freeze
  MAX_RECV_WINDOW_MS = 60_000
  DEFAULT_MAX_CLOCK_SKEW_MS = 5_000
  TERMINAL = %w[filled cancelled rejected expired].freeze
  STATES = %w[new pending_new accepted partially_filled pending_cancel cancelled filled rejected expired].freeze
  SECRET_KEYS = /secret|api.?key|signature|authorization|token/i
  module_function

  def canonical(value)
    case value
    when Hash then value.keys.sort.each_with_object({}) { |k, h| h[k] = canonical(value[k]) }
    when Array then value.map { |v| canonical(v) }
    else value
    end
  end

  def canonical_json(value) = JSON.generate(canonical(value))
  def digest(value) = "sha256:" + Digest::SHA256.hexdigest(canonical_json(value))

  def redact(value)
    case value
    when Hash
      value.each_with_object({}) do |(k, v), out|
        out[k] = (k.to_s.match?(SECRET_KEYS) ? "[REDACTED]" : redact(v))
      end
    when Array then value.map { |v| redact(v) }
    else value
    end
  end

  def signed_payload(request)
    request.reject { |k, _| %w[signature signature_type].include?(k.to_s) }
  end

  # The signer is injected by a caller. This module never reads environment variables,
  # key files, secret stores, or network endpoints.
  def sign_request(request, signer:, now_ms:, max_clock_skew_ms: DEFAULT_MAX_CLOCK_SKEW_MS)
    errors = []
    errors << "request_must_be_object" unless request.is_a?(Hash)
    return { "decision" => "quarantine", "reasons" => errors } unless errors.empty?
    ts = request["timestamp_ms"]
    recv = request["recv_window_ms"]
    errors << "timestamp_required" unless ts.is_a?(Integer) && ts.positive?
    errors << "recv_window_out_of_range" unless recv.is_a?(Integer) && recv.between?(1, MAX_RECV_WINDOW_MS)
    errors << "clock_skew_exceeded" if ts.is_a?(Integer) && (ts - now_ms).abs > max_clock_skew_ms
    errors << "client_order_id_required" unless request["client_order_id"].is_a?(String) && !request["client_order_id"].empty?
    errors << "idempotency_key_required" unless request["idempotency_key"].is_a?(String) && !request["idempotency_key"].empty?
    errors << "testnet_environment_required" unless request["environment"] == "testnet"
    errors << "live_request_forbidden" if request["live"] == true || request["real_execution"] == true
    errors << "injected_signer_required" unless signer.respond_to?(:call)
    return { "decision" => "quarantine", "reasons" => errors.uniq.sort } unless errors.empty?
    payload = canonical_json(signed_payload(request))
    signature = signer.call(payload)
    return { "decision" => "quarantine", "reasons" => ["signer_returned_empty_signature"] } unless signature.is_a?(String) && !signature.empty?
    { "decision" => "signed_review_only", "payload_digest" => digest(signed_payload(request)),
      "signature" => signature, "signature_type" => "injected_signer",
      "authority" => { "network_io_performed" => false, "credentials_read" => false,
                       "order_submitted" => false, "live_execution_enabled" => false } }
  end

  def retry_decision(response, attempt:, max_attempts:, idempotency_key:)
    return { "decision" => "quarantine", "reason" => "idempotency_key_required" } if idempotency_key.to_s.empty?
    return { "decision" => "stop", "reason" => "attempt_limit_reached" } if attempt >= max_attempts
    return { "decision" => "query_before_retry", "reason" => "ambiguous_submit_result" } if response["ambiguous"] == true
    if response["status"].to_i == 429
      delay = response["retry_after_ms"]
      return { "decision" => "hold", "reason" => "invalid_retry_after" } unless delay.is_a?(Integer) && delay.between?(0, 60_000)
      return { "decision" => "retry_after", "delay_ms" => delay, "idempotency_key" => idempotency_key }
    end
    return { "decision" => "query_before_retry", "reason" => "server_error_may_have_accepted_order" } if response["status"].to_i >= 500
    { "decision" => "do_not_retry", "reason" => "non_retryable_response" }
  end

  def reconcile(events)
    return { "decision" => "quarantine", "reasons" => ["events_required"] } unless events.is_a?(Array) && !events.empty?
    seen = {}
    last_seq = {}
    state = {}
    executed = {}
    normalized = []
    events.each do |event|
      return { "decision" => "quarantine", "reasons" => ["malformed_event"] } unless event.is_a?(Hash)
      id = event["client_order_id"]
      seq = event["sequence"]
      status = event["state"]
      qty = event["cumulative_filled_qty"]
      return { "decision" => "quarantine", "reasons" => ["invalid_event_identity"] } unless id.is_a?(String) && !id.empty? && seq.is_a?(Integer) && seq >= 0
      return { "decision" => "quarantine", "reasons" => ["unsupported_order_state"] } unless STATES.include?(status)
      return { "decision" => "quarantine", "reasons" => ["invalid_cumulative_fill"] } unless qty.is_a?(Numeric) && qty >= 0
      return { "decision" => "quarantine", "reasons" => ["live_event_forbidden"] } if event["environment"] != "testnet" || event["live"] == true
      key = [id, seq]
      fingerprint = digest(event)
      if seen.key?(key)
        return { "decision" => "quarantine", "reasons" => ["sequence_payload_conflict"] } unless seen[key] == fingerprint
        next
      end
      expected = last_seq.key?(id) ? last_seq[id] + 1 : seq
      return { "decision" => "quarantine", "reasons" => ["sequence_gap_or_reordering"] } unless seq == expected
      prior = state[id]
      return { "decision" => "quarantine", "reasons" => ["terminal_state_regression"] } if prior && TERMINAL.include?(prior) && status != prior
      prior_qty = executed.fetch(id, 0)
      return { "decision" => "quarantine", "reasons" => ["cumulative_fill_regression"] } if qty < prior_qty
      seen[key] = fingerprint
      last_seq[id] = seq
      state[id] = status
      executed[id] = qty
      normalized << { "client_order_id" => id, "sequence" => seq, "state" => status,
                      "cumulative_filled_qty" => qty, "event_digest" => fingerprint }
    end
    { "decision" => "reconciliation_review_ready", "orders" => state.keys.sort.map { |id|
        { "client_order_id" => id, "state" => state[id], "cumulative_filled_qty" => executed[id],
          "cancel_race_observed" => normalized.any? { |e| e["client_order_id"] == id && e["state"] == "pending_cancel" } &&
                                    %w[partially_filled filled].include?(state[id]) } },
      "normalized_event_count" => normalized.length, "report_digest" => digest(normalized),
      "authority" => { "network_io_performed" => false, "credentials_read" => false,
                       "exchange_order_submitted" => false, "account_read" => false,
                       "live_execution_enabled" => false, "human_review_required" => true } }
  end
end
