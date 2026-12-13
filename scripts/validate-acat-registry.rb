#!/usr/bin/env ruby
# frozen_string_literal: true

require "yaml"

path = ARGV.fetch(0, "docs/ACAT-INTEGRATION-REGISTRY.v1.yaml")
abort "Registry file not found: #{path}" unless File.file?(path)

begin
  registry = YAML.safe_load_file(path, permitted_classes: [], permitted_symbols: [], aliases: false)
rescue Psych::Exception => e
  abort "YAML parse failed: #{e.message}"
end

abort "Registry root must be a mapping" unless registry.is_a?(Hash)
meta = registry.fetch("registry", nil)
abort "Missing registry metadata" unless meta.is_a?(Hash)
abort "Unexpected registry id" unless meta["id"] == "acat.integration-registry"
abort "Registry version must be 1" unless meta["version"] == 1

allowed_statuses = %w[discovered configured connected tested production_approved degraded retired]
integrations = registry["integrations"]
abort "integrations must be a non-empty array" unless integrations.is_a?(Array) && !integrations.empty?

ids = integrations.map { |item| item.is_a?(Hash) ? item["id"] : nil }
abort "Every integration must have a unique non-empty id" unless ids.all? { |id| id.is_a?(String) && !id.empty? } && ids.uniq.length == ids.length

required = %w[id provider role status environment capabilities evidence permissions_policy health_check risk]
integrations.each do |item|
  abort "Each integration must be a mapping" unless item.is_a?(Hash)
  missing = required.reject { |key| item.key?(key) && !item[key].nil? }
  abort "#{item["id"] || "(unknown)"} missing fields: #{missing.join(", ")}" unless missing.empty?
  abort "#{item["id"]}: invalid status #{item["status"].inspect}" unless allowed_statuses.include?(item["status"])
  %w[capabilities evidence permissions_policy].each do |key|
    value = item[key]
    abort "#{item["id"]}: #{key} must be a non-empty array" unless value.is_a?(Array) && !value.empty?
  end
  abort "#{item["id"]}: health_check must be a non-empty string" unless item["health_check"].is_a?(String) && !item["health_check"].empty?
end

event = registry.fetch("event_contract", nil)
abort "Missing event contract" unless event.is_a?(Hash)
%w[event_id event_type schema_version occurred_at received_at source environment correlation_id idempotency_key actor resource_ref sensitivity approval_state].each do |field|
  abort "Missing required event field: #{field}" unless Array(event["required_fields"]).include?(field)
end

adapter = registry.fetch("provider_adapter_contract", nil)
abort "Missing provider adapter contract" unless adapter.is_a?(Hash)
%w[health_check validate execute normalize_error].each do |method|
  abort "Missing adapter method: #{method}" unless Array(adapter["required_methods"]).include?(method)
end

puts "ACAT registry validation passed: #{integrations.length} integrations, #{ids.uniq.length} unique ids."
