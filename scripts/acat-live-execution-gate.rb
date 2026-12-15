#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "digest"

module ACAT
  module LiveExecutionGate
    module_function

    def evaluate(input)
      input = {} unless input.is_a?(Hash)
      digest = input["order_digest"]
      digest_valid = digest.is_a?(String) && digest.match?(/\A[0-9a-f]{64}\z/)
      report = {
        "schema" => "acat.live-execution-gate",
        "schema_version" => 1,
        "decision" => "blocked",
        "reason" => "live_execution_adapter_not_connected",
        "order_digest_present" => digest_valid,
        "execution_adapter_attested" => false,
        "independent_risk_approval" => false,
        "owner_approval" => false,
        "kill_switch_clear" => false,
        "execution_performed" => false,
        "authority" => {
          "exchange_contacted" => false,
          "credentials_accessed" => false,
          "order_created" => false,
          "order_cancelled" => false,
          "funds_transferred" => false,
          "withdrawal_requested" => false
        }
      }
      report["report_digest"] = Digest::SHA256.hexdigest(JSON.generate(report))
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::LiveExecutionGate.evaluate(JSON.parse(STDIN.read)))
  rescue JSON::ParserError
    puts JSON.pretty_generate(ACAT::LiveExecutionGate.evaluate({}))
    exit 2
  end
end
