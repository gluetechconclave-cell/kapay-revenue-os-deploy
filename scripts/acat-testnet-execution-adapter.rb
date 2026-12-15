#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "digest"
require "bigdecimal"

module ACAT
  module TestnetExecutionAdapter
    module_function

    STATUSES = %w[accepted partially_filled filled cancelled rejected expired].freeze

    def canonical(value)
      case value
      when Hash
        value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
      when Array
        value.map { |item| canonical(item) }
      else
        value
      end
    end

    def digest(value)
      "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(value)))}"
    end

    def decimal(value, field, positive: false, non_negative: false)
      unless value.is_a?(String) || value.is_a?(Integer)
        raise ArgumentError, "#{field} must be a decimal string or integer"
      end
      number = BigDecimal(value.to_s)
      raise ArgumentError, "#{field} must be finite" unless number.finite?
      raise ArgumentError, "#{field} must be positive" if positive && !number.positive?
      raise ArgumentError, "#{field} must be non-negative" if non_negative && number.negative?
      number
    rescue ArgumentError
      raise
    rescue StandardError
      raise ArgumentError, "#{field} is invalid"
    end

    def amount(value)
      text = value.to_s("F")
      text.sub!(/(\.\d*?)0+\z/, '\\1')
      text.sub!(/\.\z/, "")
      text.empty? || text == "-0" ? "0" : text
    end

    def authority
      {
        "exchange_contacted" => false,
        "credentials_accessed" => false,
        "request_signed" => false,
        "real_order_created" => false,
        "real_order_cancelled" => false,
        "funds_transferred" => false,
        "withdrawal_enabled" => false,
        "database_written" => false,
        "live_order_authorized" => false
      }
    end

    def reject(reason, order_id = nil)
      report = {
        "schema" => "acat.testnet-execution-report",
        "version" => 1,
        "decision" => "quarantine",
        "reason" => reason,
        "order" => {
          "client_order_id" => order_id,
          "status" => "quarantined",
          "requested_quantity" => nil,
          "filled_quantity" => "0",
          "remaining_quantity" => nil,
          "filled_notional" => "0",
          "fees" => "0",
          "fills" => []
        },
        "reconciliation" => {
          "input_event_count" => 0,
          "applied_event_count" => 0,
          "duplicates_ignored" => 0,
          "balanced" => false
        },
        "authority" => authority
      }
      report["report_digest"] = digest(report)
      report
    end

    def run(input)
      return reject("input must be an object") unless input.is_a?(Hash)
      return reject("mode must be exactly testnet_simulation") unless input["mode"] == "testnet_simulation"

      policy = input["policy"]
      order = input["order"]
      events = input["events"]
      return reject("policy must be an object") unless policy.is_a?(Hash)
      return reject("order must be an object") unless order.is_a?(Hash)
      return reject("events must be an array") unless events.is_a?(Array)
      return reject("event count exceeds 10000") if events.length > 10_000

      client_order_id = order["client_order_id"]
      raise ArgumentError, "client_order_id is required" unless client_order_id.is_a?(String) && !client_order_id.strip.empty?
      venue = order["venue"]
      instrument = order["instrument_id"]
      side = order["side"]
      %w[allowed_venues allowed_instruments allowed_sides].each do |field|
        value = policy[field]
        raise ArgumentError, "#{field} must be a non-empty array" unless value.is_a?(Array) && !value.empty?
      end
      raise ArgumentError, "venue is not allowed" unless policy["allowed_venues"].include?(venue)
      raise ArgumentError, "instrument is not allowed" unless policy["allowed_instruments"].include?(instrument)
      raise ArgumentError, "side is not allowed" unless policy["allowed_sides"].include?(side)
      raise ArgumentError, "side must be buy or sell" unless %w[buy sell].include?(side)
      raise ArgumentError, "time_in_force is invalid" unless %w[GTC IOC FOK].include?(order["time_in_force"])

      requested = decimal(order["quantity"], "order quantity", positive: true)
      limit_price = decimal(order["limit_price"], "order limit_price", positive: true)
      max_notional = decimal(policy.fetch("max_order_notional"), "max_order_notional", positive: true)
      requested_notional = requested * limit_price
      raise ArgumentError, "max_order_notional exceeded" if requested_notional > max_notional
      max_fee = decimal(policy.fetch("max_fee"), "max_fee", non_negative: true)

      status = "submitted"
      exchange_order_id = nil
      fills = []
      filled_quantity = BigDecimal("0")
      filled_notional = BigDecimal("0")
      total_fees = BigDecimal("0")
      seen_ids = {}
      seen_keys = {}
      last_sequence = 0
      last_time = -1
      duplicates = 0
      applied = 0

      events.each_with_index do |event, index|
        raise ArgumentError, "event #{index} must be an object" unless event.is_a?(Hash)
        event_id = event["event_id"]
        key = event["idempotency_key"]
        unless [event_id, key].all? { |value| value.is_a?(String) && !value.strip.empty? }
          raise ArgumentError, "event #{index} requires event_id and idempotency_key"
        end
        event_digest = digest(event)
        if seen_ids.key?(event_id) || seen_keys.key?(key)
          prior_digest = seen_ids[event_id] || seen_keys[key]
          if prior_digest == event_digest
            duplicates += 1
            next
          end
          raise ArgumentError, "idempotency collision at event #{index}"
        end

        sequence = event["sequence"]
        occurred_at = event["occurred_at_ms"]
        raise ArgumentError, "event sequence must increase strictly" unless sequence.is_a?(Integer) && sequence > last_sequence
        raise ArgumentError, "event occurred_at_ms must be a non-negative integer" unless occurred_at.is_a?(Integer) && occurred_at >= 0
        raise ArgumentError, "event timestamp moved backwards" if occurred_at < last_time
        last_sequence = sequence
        last_time = occurred_at

        case event["type"]
        when "status"
          next_status = event["status"]
          raise ArgumentError, "unsupported order status" unless STATUSES.include?(next_status)
          incoming_order_id = event["exchange_order_id"]
          if exchange_order_id && incoming_order_id != exchange_order_id
            raise ArgumentError, "exchange_order_id changed during lifecycle"
          end
          exchange_order_id ||= incoming_order_id
          case next_status
          when "accepted"
            raise ArgumentError, "accepted status requires submitted order" unless status == "submitted"
          when "partially_filled"
            unless %w[accepted partially_filled].include?(status) && filled_quantity.positive? && filled_quantity < requested
              raise ArgumentError, "partially_filled status requires a partial fill"
            end
          when "filled"
            unless %w[accepted partially_filled].include?(status) && filled_quantity == requested
              raise ArgumentError, "filled status requires full quantity"
            end
          when "cancelled", "expired"
            unless %w[accepted partially_filled].include?(status)
              raise ArgumentError, "#{next_status} status requires accepted order"
            end
          when "rejected"
            raise ArgumentError, "rejected status requires submitted order" unless status == "submitted" && filled_quantity.zero?
          end
          status = next_status
        when "fill"
          raise ArgumentError, "fill received before order acceptance" unless %w[accepted partially_filled].include?(status)
          fill_id = event["fill_id"]
          raise ArgumentError, "fill_id is required" unless fill_id.is_a?(String) && !fill_id.strip.empty?
          raise ArgumentError, "duplicate fill_id" if fills.any? { |fill| fill["fill_id"] == fill_id }
          if event.key?("instrument_id") && event["instrument_id"] != instrument
            raise ArgumentError, "fill instrument does not match order"
          end
          if event.key?("side") && event["side"] != side
            raise ArgumentError, "fill side does not match order"
          end
          quantity = decimal(event["quantity"], "fill quantity", positive: true)
          price = decimal(event["price"], "fill price", positive: true)
          fee = decimal(event.fetch("fee", "0"), "fill fee", non_negative: true)
          if side == "buy" && price > limit_price
            raise ArgumentError, "buy fill price exceeds limit_price"
          end
          if side == "sell" && price < limit_price
            raise ArgumentError, "sell fill price is below limit_price"
          end
          raise ArgumentError, "fill quantity exceeds requested quantity" if filled_quantity + quantity > requested
          raise ArgumentError, "max_fee exceeded" if total_fees + fee > max_fee
          filled_quantity += quantity
          filled_notional += quantity * price
          total_fees += fee
          fills << {
            "fill_id" => fill_id,
            "quantity" => amount(quantity),
            "price" => amount(price),
            "notional" => amount(quantity * price),
            "fee" => amount(fee)
          }
          status = "partially_filled" if filled_quantity < requested
        else
          raise ArgumentError, "unsupported event type: #{event['type']}"
        end

        seen_ids[event_id] = event_digest
        seen_keys[key] = event_digest
        applied += 1
      end

      report = {
        "schema" => "acat.testnet-execution-report",
        "version" => 1,
        "decision" => "reconciled",
        "order" => {
          "client_order_id" => client_order_id,
          "exchange_order_id" => exchange_order_id,
          "venue" => venue,
          "instrument_id" => instrument,
          "side" => side,
          "status" => status,
          "requested_quantity" => amount(requested),
          "filled_quantity" => amount(filled_quantity),
          "remaining_quantity" => amount(requested - filled_quantity),
          "filled_notional" => amount(filled_notional),
          "fees" => amount(total_fees),
          "fills" => fills
        },
        "reconciliation" => {
          "input_event_count" => events.length,
          "applied_event_count" => applied,
          "duplicates_ignored" => duplicates,
          "balanced" => filled_quantity <= requested
        },
        "authority" => authority
      }
      report["report_digest"] = digest(report)
      report
    rescue KeyError => error
      reject("missing field: #{error.key}", client_order_id)
    rescue ArgumentError, TypeError => error
      reject(error.message, client_order_id)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::TestnetExecutionAdapter.run(JSON.parse(STDIN.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end
