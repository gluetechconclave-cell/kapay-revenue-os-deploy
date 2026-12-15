# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module FederatedTaskLedger
    TERMINAL = %w[succeeded failed rejected cancelled expired].freeze
    TRANSITIONS = {
      nil => %w[received], "received" => %w[validated cancelled expired],
      "validated" => %w[planned cancelled expired], "planned" => %w[approval_pending approved cancelled expired],
      "approval_pending" => %w[approved rejected cancelled expired], "approved" => %w[dispatched cancelled expired],
      "dispatched" => %w[succeeded failed]
    }.freeze
    module_function

    def canonical(value)
      case value
      when Hash then value.keys.sort.to_h { |k| [k, canonical(value[k])] }
      when Array then value.map { |v| canonical(v) }
      else value
      end
    end

    def digest(value)
      Digest::SHA256.hexdigest(JSON.generate(canonical(value)))
    end

    def verify(events, now: Time.now.utc)
      errors = []
      return report(false, ["events must be a non-empty array"], 0) unless events.is_a?(Array) && !events.empty?
      ids, idempotency = {}, {}
      previous, identity, state, last_time = nil, nil, nil, nil

      events.each_with_index do |event, i|
        label = "event[#{i}]"
        unless event.is_a?(Hash)
          errors << "#{label}: must be an object"
          next
        end
        required = %w[task_id correlation_id idempotency_key task_digest event_id sequence event_type occurred_at actor_class previous_event_digest event_digest evidence_ref]
        missing = required.reject { |k| event.key?(k) }
        unless missing.empty?
          errors << "#{label}: missing #{missing.join(",")}"
          next
        end

        current_identity = [event["task_id"], event["correlation_id"], event["task_digest"]]
        errors << "#{label}: task identity drift" if identity && current_identity != identity
        identity ||= current_identity
        errors << "#{label}: duplicate event_id" if ids[event["event_id"]]
        ids[event["event_id"]] = true
        errors << "#{label}: sequence gap or duplicate" unless event["sequence"] == i + 1
        key = event["idempotency_key"]
        errors << "#{label}: idempotency collision" if idempotency[key] && idempotency[key] != event["task_id"]
        idempotency[key] = event["task_id"]
        errors << "#{label}: previous digest mismatch" unless event["previous_event_digest"] == previous

        begin
          timestamp = Time.iso8601(event["occurred_at"]).utc
          errors << "#{label}: future timestamp" if timestamp > now + 60
          errors << "#{label}: timestamp regression" if last_time && timestamp < last_time
          last_time = timestamp
        rescue StandardError
          errors << "#{label}: invalid timestamp"
        end

        expected = digest(event.reject { |k, _| k == "event_digest" })
        errors << "#{label}: event digest mismatch" unless event["event_digest"] == expected
        allowed = TRANSITIONS.fetch(state, [])
        errors << "#{label}: illegal transition" unless allowed.include?(event["event_type"])
        errors << "#{label}: terminal state reopened" if TERMINAL.include?(state)
        state = event["event_type"]
        previous = event["event_digest"]
      end
      report(errors.empty?, errors, events.length, state)
    end

    def report(valid, errors, count, state = nil)
      {"schema_version"=>"1.0","valid"=>valid,"event_count"=>count,"final_state"=>state,
       "errors"=>errors,"execution"=>"not_executed","provider_mutations"=>false}
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse(STDIN.read)
    result = ACAT::FederatedTaskLedger.verify(input.fetch("events"))
    puts JSON.pretty_generate(result)
    exit(result["valid"] ? 0 : 1)
  rescue StandardError => e
    warn "invalid input: #{e.class}"
    exit 2
  end
end
