#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACATMarketDataReplay
  module_function
  def canonical(value)
    case value
    when Hash then value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
    when Array then value.map { |item| canonical(item) }
    else value
    end
  end
  def digest(value)
    "sha256:" + Digest::SHA256.hexdigest(JSON.generate(canonical(value)))
  end
  def report(decision, reasons, input_digest, event_digest, bars, metrics)
    body = {
      "schema"=>"acat.market-data-replay-report", "version"=>1,
      "decision"=>decision, "reasons"=>reasons.uniq.sort,
      "input_digest"=>input_digest, "event_digest"=>event_digest,
      "bars"=>bars, "bar_digest"=>digest(bars), "metrics"=>metrics,
      "authority"=>{
        "exchange_contacted"=>false, "account_accessed"=>false, "credentials_accessed"=>false,
        "order_created"=>false, "order_cancelled"=>false, "funds_transferred"=>false,
        "portfolio_written"=>false, "memory_written"=>false, "database_written"=>false,
        "live_mode_enabled"=>false, "order_submission_enabled"=>false, "human_review_required"=>true
      }
    }
    body["report_digest"] = digest(body)
    body
  end
  def evaluate(input)
    unless input.is_a?(Hash) && input["schema"]=="acat.market-data-replay-request" &&
           input["version"]==1 && input["mode"]=="deterministic_replay_only"
      return report("quarantine",["invalid_schema_version_or_mode"],nil,nil,[],{})
    end
    input_digest=digest(input); errors=[]; holds=[]
    %w[venue symbol].each { |key| errors << "invalid_#{key}" unless input[key].is_a?(String) && !input[key].strip.empty? }
    interval=input["bar_interval_ms"]; errors << "invalid_bar_interval_ms" unless interval.is_a?(Integer) && interval.positive?
    max_lateness=input["max_lateness_ms"]; errors << "invalid_max_lateness_ms" unless max_lateness.is_a?(Integer) && max_lateness>=0
    max_capture_lag=input["max_capture_lag_ms"]; errors << "invalid_max_capture_lag_ms" unless max_capture_lag.is_a?(Integer) && max_capture_lag>=0
    expected=input["expected_event_count"]; errors << "invalid_expected_event_count" unless expected.is_a?(Integer) && expected.positive?
    events=input["events"]; errors << "invalid_events" unless events.is_a?(Array) && !events.empty?
    return report("quarantine",errors,input_digest,nil,[],{}) unless errors.empty?

    ids=[]; source_sequences={}; last_sequence={}; max_event_time=nil
    late_count=0; gap_count=0; stale_count=0; normalized=[]
    events.each_with_index do |event,index|
      unless event.is_a?(Hash)
        errors << "malformed_event_#{index}"
        next
      end
      required=%w[event_id source_id venue symbol type sequence event_time_ms captured_at_ms]
      unless (required-event.keys).empty?
        errors << "missing_fields_event_#{index}"
        next
      end
      event_errors=[]
      event_errors << "invalid_event_id_#{index}" unless event["event_id"].is_a?(String) && !event["event_id"].empty?
      event_errors << "invalid_source_id_#{index}" unless event["source_id"].is_a?(String) && !event["source_id"].empty?
      event_errors << "venue_mismatch_event_#{index}" unless event["venue"]==input["venue"]
      event_errors << "symbol_mismatch_event_#{index}" unless event["symbol"]==input["symbol"]
      event_errors << "invalid_sequence_event_#{index}" unless event["sequence"].is_a?(Integer) && event["sequence"].positive?
      %w[event_time_ms captured_at_ms].each { |key| event_errors << "invalid_#{key}_event_#{index}" unless event[key].is_a?(Integer) && event[key].positive? }
      if event["event_time_ms"].is_a?(Integer) && event["captured_at_ms"].is_a?(Integer)
        event_errors << "capture_before_event_time_#{index}" if event["captured_at_ms"]<event["event_time_ms"]
      end
      case event["type"]
      when "quote"
        bid=event["bid"]; ask=event["ask"]
        event_errors << "invalid_quote_values_#{index}" unless bid.is_a?(Numeric) && ask.is_a?(Numeric) && bid.finite? && ask.finite? && bid.positive? && ask>=bid
      when "trade"
        price=event["price"]; qty=event["quantity"]
        event_errors << "invalid_trade_values_#{index}" unless price.is_a?(Numeric) && qty.is_a?(Numeric) && price.finite? && qty.finite? && price.positive? && qty.positive?
      else
        event_errors << "unsupported_event_type_#{index}"
      end
      errors.concat(event_errors)
      next unless event_errors.empty?

      id=event["event_id"]; errors << "duplicate_event_id" if ids.include?(id); ids << id
      source=event["source_id"]; seq=event["sequence"]; pair=[source,seq]
      errors << "duplicate_source_sequence" if source_sequences[pair]
      source_sequences[pair]=true
      if last_sequence.key?(source)
        if seq<=last_sequence[source]
          errors << "non_monotonic_source_sequence"
        elsif seq>last_sequence[source]+1
          gap_count += seq-last_sequence[source]-1
        end
      end
      last_sequence[source]=seq if !last_sequence.key?(source) || seq>last_sequence[source]
      event_time=event["event_time_ms"]
      late_count += 1 if max_event_time && event_time<max_event_time
      max_event_time=[max_event_time || event_time,event_time].max
      stale_count += 1 if event["captured_at_ms"]-event_time>max_capture_lag
      normalized << event
    end
    errors << "expected_event_count_mismatch" unless events.length==expected
    return report("quarantine",errors,input_digest,nil,[],{}) unless errors.empty?

    holds << "source_sequence_gap:#{gap_count}" if gap_count.positive?
    holds << "late_events_beyond_bound" if normalized.any? { |e| e["event_time_ms"]<max_event_time-max_lateness }
    holds << "capture_lag_exceeds_limit:#{stale_count}" if stale_count.positive?
    ordered=normalized.sort_by { |e| [e["event_time_ms"],e["sequence"],e["source_id"],e["event_id"]] }
    event_digest=digest(ordered); bars_by_start={}
    ordered.each do |event|
      next unless event["type"]=="trade"
      start=(event["event_time_ms"]/interval)*interval
      bar=(bars_by_start[start] ||= {"start_time_ms"=>start,"open"=>event["price"],"high"=>event["price"],"low"=>event["price"],"close"=>event["price"],"volume"=>0.0,"trade_count"=>0})
      bar["high"]=[bar["high"],event["price"]].max; bar["low"]=[bar["low"],event["price"]].min
      bar["close"]=event["price"]; bar["volume"]+=event["quantity"]; bar["trade_count"]+=1
    end
    bars=bars_by_start.keys.sort.map { |key| bars_by_start[key].tap { |bar| bar["volume"]=bar["volume"].round(12) } }
    holds << "no_trade_bars_available" if bars.empty?
    holds << "late_events_within_replay_window:#{late_count}" if late_count.positive?
    metrics={"received_events"=>events.length,"ordered_events"=>ordered.length,
      "quote_events"=>ordered.count { |e| e["type"]=="quote" },"trade_events"=>ordered.count { |e| e["type"]=="trade" },
      "late_events"=>late_count,"sequence_gaps"=>gap_count,"stale_capture_events"=>stale_count,"bar_count"=>bars.length}
    report(holds.empty? ? "deterministic_replay_ready_for_human_review" : "hold",holds,input_digest,event_digest,bars,metrics)
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACATMarketDataReplay.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end
