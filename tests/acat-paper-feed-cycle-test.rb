# frozen_string_literal: true
require "json"
require "open3"

fixture = JSON.parse(File.read("tests/fixtures/acat-market-observation-valid.json"))
raw = fixture.fetch("payload").reject { |key, _| %w[eventTime closeTime E].include?(key) }
env = { "ACAT_CAPTURED_AT_MS" => "1800000000200", "GITHUB_RUN_ID" => "test-run-1" }
stdout, stderr, status = Open3.capture3(env, "ruby", "scripts/acat-paper-feed-cycle.rb", stdin_data: JSON.generate(raw))
raise stderr unless status.success?
report = JSON.parse(stdout)
raise "event not accepted" unless report.dig("market_observation", "accepted") == true
raise "unexpected trade intent" unless report.dig("paper_engine", "decision") == "no_order_without_approved_strategy_intent"
raise "simulated fill must not be created" unless report.dig("paper_engine", "simulated_fill_created") == false
raise "live order must remain disabled" unless report.dig("authority", "live_order_created") == false

puts "paper feed cycle tests: PASS"
