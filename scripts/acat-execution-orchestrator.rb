#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "digest"
require_relative "acat-governed-paper-cycle"
require_relative "acat-testnet-execution-adapter"
require_relative "acat-live-execution-gate"

module ACAT
  module ExecutionOrchestrator
    module_function

    MODES = %w[paper testnet_simulation live].freeze

    def run(input)
      return deny("input must be an object") unless input.is_a?(Hash)

      mode = input["mode"]
      return deny("mode must be one of: #{MODES.join(', ')}") unless MODES.include?(mode)

      correlation_id = input["correlation_id"]
      unless correlation_id.is_a?(String) && correlation_id.match?(/\A[a-zA-Z0-9._:-]{8,128}\z/)
        return deny("correlation_id must be 8-128 safe characters")
      end

      payload = input.reject { |key, _| key == "correlation_id" }
      result = case mode
               when "paper"
                 GovernedPaperCycle.run(payload)
               when "testnet_simulation"
                 TestnetExecutionAdapter.run(payload)
               when "live"
                 LiveExecutionGate.evaluate({
                   "order_digest" => input["order_digest"],
                   "correlation_id" => correlation_id
                 })
               end

      report = {
        "schema" => "acat.execution-orchestrator-report",
        "version" => 1,
        "mode" => mode,
        "correlation_id" => correlation_id,
        "decision" => normalize_decision(mode, result),
        "result" => result,
        "authority" => {
          "paper_only" => mode == "paper",
          "testnet_simulation_only" => mode == "testnet_simulation",
          "live_execution_performed" => false,
          "exchange_contacted_by_orchestrator" => false,
          "credentials_accessed_by_orchestrator" => false,
          "funds_transferred" => false,
          "withdrawals_enabled" => false
        }
      }
      report["report_digest"] = Digest::SHA256.hexdigest(JSON.generate(report))
      report
    rescue StandardError => error
      deny("orchestration_error: #{error.class}")
    end

    def normalize_decision(mode, result)
      return result["decision"] if mode == "live"
      return result["decision"] if mode == "testnet_simulation"
      result["decision"] || "paper_cycle_quarantined"
    end
    private_class_method :normalize_decision

    def deny(reason)
      report = {
        "schema" => "acat.execution-orchestrator-report",
        "version" => 1,
        "mode" => nil,
        "decision" => "deny",
        "reason" => reason,
        "result" => nil,
        "authority" => {
          "paper_only" => false,
          "testnet_simulation_only" => false,
          "live_execution_performed" => false,
          "exchange_contacted_by_orchestrator" => false,
          "credentials_accessed_by_orchestrator" => false,
          "funds_transferred" => false,
          "withdrawals_enabled" => false
        }
      }
      report["report_digest"] = Digest::SHA256.hexdigest(JSON.generate(report))
      report
    end
    private_class_method :deny
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::ExecutionOrchestrator.run(JSON.parse(STDIN.read)))
  rescue JSON::ParserError
    warn JSON.generate("error" => "invalid_json")
    exit 2
  end
end
