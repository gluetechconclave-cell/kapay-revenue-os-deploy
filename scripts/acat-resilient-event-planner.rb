# frozen_string_literal: true
require "json"
require "time"

module ACAT
  module ResilientEventPlanner
    OUTCOMES = %w[transient_failure timeout permanent_failure acknowledged].freeze
    IDEMPOTENT = %w[provider_supported adapter_enforced].freeze
    OPERATIONS = %w[read write deploy delete message financial permission_change].freeze
    module_function

    def plan(event, now: Time.now.utc, previous_sequences: {})
      errors = []
      return report(false, ["event must be an object"]) unless event.is_a?(Hash)

      required = %w[schema_version event_id task_id correlation_id partition_key sequence event_type occurred_at expires_at idempotency_key payload_digest operation idempotency delivery attempts]
      missing = required - event.keys
      errors << "missing fields: #{missing.join(",")}" unless missing.empty?
      return report(false, errors) unless errors.empty?

      errors << "unsupported schema version" unless event["schema_version"] == "1.0"
      %w[event_id task_id correlation_id partition_key event_type idempotency_key].each do |key|
        errors << "#{key} must be a non-empty string" unless event[key].is_a?(String) && !event[key].empty?
      end
      errors << "sequence must be positive integer" unless event["sequence"].is_a?(Integer) && event["sequence"].positive?
      errors << "invalid payload digest" unless event["payload_digest"].to_s.match?(/\A[a-f0-9]{64}\z/)
      errors << "invalid operation" unless OPERATIONS.include?(event["operation"])
      errors << "invalid idempotency declaration" unless (IDEMPOTENT + ["not_supported"]).include?(event["idempotency"])

      delivery = event["delivery"]
      unless delivery.is_a?(Hash)
        errors << "delivery must be an object"
        return report(false, errors)
      end
      errors << "exactly-once semantics are prohibited" unless delivery["semantics"] == "at_least_once"
      max_attempts = delivery["max_attempts"]
      base = delivery["base_delay_ms"]
      ceiling = delivery["max_delay_ms"]
      jitter = delivery["jitter_percent"]
      errors << "max_attempts outside 1..6" unless max_attempts.is_a?(Integer) && max_attempts.between?(1, 6)
      errors << "base_delay_ms outside 100..300000" unless base.is_a?(Integer) && base.between?(100, 300_000)
      errors << "max_delay_ms outside 100..3600000" unless ceiling.is_a?(Integer) && ceiling.between?(100, 3_600_000)
      errors << "max_delay_ms must be >= base_delay_ms" if base.is_a?(Integer) && ceiling.is_a?(Integer) && ceiling < base
      errors << "jitter_percent outside 0..30" unless jitter.is_a?(Integer) && jitter.between?(0, 30)

      begin
        occurred = Time.iso8601(event["occurred_at"]).utc
        expires = Time.iso8601(event["expires_at"]).utc
        errors << "expires_at must be after occurred_at" unless expires > occurred
      rescue StandardError
        errors << "invalid event timestamps"
        occurred = expires = nil
      end

      attempts = event["attempts"]
      unless attempts.is_a?(Array) && attempts.length <= 6
        errors << "attempts must be an array of at most 6"
        attempts = []
      end
      attempts.each_with_index do |attempt, index|
        unless attempt.is_a?(Hash) && attempt["attempt"] == index + 1 && OUTCOMES.include?(attempt["outcome"])
          errors << "attempt history must be contiguous and use a supported outcome"
          next
        end
        begin
          at = Time.iso8601(attempt["occurred_at"]).utc
          errors << "attempt timestamp outside event lifetime" if occurred && expires && (at < occurred || at > expires)
        rescue StandardError
          errors << "invalid attempt timestamp"
        end
      end
      errors << "attempt count exceeds max_attempts" if max_attempts.is_a?(Integer) && attempts.length > max_attempts
      prior = previous_sequences[event["partition_key"]]
      errors << "partition sequence is not strictly increasing" if prior && event["sequence"].is_a?(Integer) && event["sequence"] <= prior
      return report(false, errors) unless errors.empty?

      last = attempts.last && attempts.last["outcome"]
      result = if now.utc >= expires
        ["quarantine", "event_expired", nil]
      elsif last == "acknowledged"
        ["acknowledged", "provider_receipt_required_for_completion", nil]
      elsif last == "permanent_failure"
        ["quarantine", "permanent_failure", nil]
      elsif attempts.any? && attempts.length >= max_attempts
        ["quarantine", "retry_budget_exhausted", nil]
      elsif last == "timeout" && !IDEMPOTENT.include?(event["idempotency"])
        ["reconcile", "ambiguous_non_idempotent_timeout", nil]
      elsif last == "transient_failure" || last == "timeout"
        ["retry_candidate", "transient_failure", retry_delay(base, ceiling, attempts.length)]
      elsif attempts.empty?
        ["dispatch_candidate", "first_delivery", 0]
      else
        ["quarantine", "unsupported_attempt_state", nil]
      end

      if event.key?("replay_approval_ref") && (event["replay_approval_ref"].to_s.empty? || result[0] != "quarantine")
        errors << "replay approval reference is only valid for a quarantined event"
      end
      if event["replay_approval_ref"] && result[0] == "quarantine"
        result = ["replay_review_required", "approval_reference_present_revalidate_policy", nil]
      end
      report(errors.empty?, errors, {
        "event_id" => event["event_id"],
        "partition_key" => event["partition_key"],
        "sequence" => event["sequence"],
        "decision" => result[0],
        "reason" => result[1],
        "delay_ceiling_ms" => result[2],
        "automatic_replay" => false,
        "delivery_semantics" => "at_least_once"
      })
    end

    def retry_delay(base, ceiling, attempt_count)
      [[base * (2**[attempt_count - 1, 0].max), ceiling].min, ceiling].min
    end

    def report(valid, errors, plan = nil)
      payload = {
        "schema_version" => "1.0", "valid" => valid, "errors" => errors,
        "execution" => "not_executed", "provider_mutations" => false,
        "queue_persistence" => false
      }
      payload["plan"] = plan if plan
      payload
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse(STDIN.read)
    output = ACAT::ResilientEventPlanner.plan(input.fetch("event"), previous_sequences: input.fetch("previous_sequences", {}))
    puts JSON.pretty_generate(output)
    exit(output["valid"] ? 0 : 1)
  rescue StandardError => e
    warn "invalid input: #{e.class}"
    exit 2
  end
end
