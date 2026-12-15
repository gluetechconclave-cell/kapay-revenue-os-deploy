# frozen_string_literal: true
require "json"
require "open3"

input = {
  "mode" => "live",
  "order_digest" => "a" * 64,
  "owner_approval" => true,
  "independent_risk_approval" => true,
  "kill_switch_clear" => true
}
stdout, stderr, status = Open3.capture3("ruby", "scripts/acat-live-execution-gate.rb", stdin_data: JSON.generate(input))
raise stderr unless status.success?
report = JSON.parse(stdout)
raise "gate must block" unless report["decision"] == "blocked"
raise "adapter must remain unattested" unless report["execution_adapter_attested"] == false
raise "execution must not occur" unless report["execution_performed"] == false
raise "order must not be created" unless report.dig("authority", "order_created") == false
raise "funds must not move" unless report.dig("authority", "funds_transferred") == false

puts "live execution gate tests: PASS"
