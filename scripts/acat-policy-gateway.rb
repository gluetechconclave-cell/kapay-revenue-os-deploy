# frozen_string_literal: true
require "json"
require "time"
require "digest"

module ACAT
  module PolicyGateway
    PROVIDERS = %w[github cloudflare supabase exa tinyfish posthog vercel n8n apps_script telegram admitad rewardful].freeze
    OPERATIONS = %w[read write deploy delete message financial permission_change].freeze
    SIDE_EFFECTS = %w[none external irreversible customer_visible security_sensitive].freeze
    module_function

    def evaluate(request, now: Time.now.utc, max_evidence_age: 86_400)
      errors = []
      return decision("hold", ["request must be an object"]) unless request.is_a?(Hash)
      required = %w[task_id task_digest provider capability operation target_resource environment data_classification requested_scopes cost_tier side_effects evidence]
      missing = required.reject { |k| request.key?(k) }
      return decision("hold", ["missing fields: #{missing.join(",")}"]) unless missing.empty?

      errors << "unknown provider" unless PROVIDERS.include?(request["provider"])
      errors << "invalid operation" unless OPERATIONS.include?(request["operation"])
      errors << "invalid environment" unless %w[development preview staging production].include?(request["environment"])
      errors << "unknown data classification" if request["data_classification"] == "unknown"
      errors << "invalid data classification" unless %w[public internal confidential restricted].include?(request["data_classification"])
      errors << "unknown cost tier" unless %w[free existing_quota paid].include?(request["cost_tier"])
      errors << "scopes must be a unique array" unless request["requested_scopes"].is_a?(Array) && request["requested_scopes"].uniq == request["requested_scopes"]
      errors << "invalid side effects" unless request["side_effects"].is_a?(Array) && (request["side_effects"] - SIDE_EFFECTS).empty?
      evidence = request["evidence"]
      unless evidence.is_a?(Hash) && %w[observed tested connected].include?(evidence["status"])
        errors << "evidence is not usable"
      else
        begin
          age = now - Time.iso8601(evidence.fetch("observed_at")).utc
          errors << "evidence is stale or future-dated" if age.negative? || age > max_evidence_age
        rescue StandardError
          errors << "invalid evidence timestamp"
        end
        errors << "invalid evidence digest" unless evidence["digest"].to_s.match?(/\A[a-f0-9]{64}\z/)
      end
      return decision("hold", errors) unless errors.empty?

      high_risk = request["environment"] == "production" ||
        request["operation"] != "read" ||
        request["data_classification"] == "restricted" ||
        request["cost_tier"] == "paid" ||
        (request["side_effects"] & %w[external irreversible customer_visible security_sensitive]).any?

      if request["cost_tier"] == "paid" || request["data_classification"] == "restricted" && request["operation"] != "read"
        return decision("deny", ["policy prohibits this cost/data combination without a separate policy revision"])
      end

      if high_risk
        approval = verify_binding(request["approval"], request, now)
        return decision("approval_required", ["human approval required", *approval[:errors]], approval_binding_valid: approval[:valid])
      end

      if request["operation"] == "read" && %w[free existing_quota].include?(request["cost_tier"]) &&
          %w[public internal confidential].include?(request["data_classification"]) &&
          %w[development preview staging].include?(request["environment"])
        return decision("allow_read_only_candidate", ["read-only candidate; this is not execution authorization"], approval_binding_valid: false)
      end
      decision("hold", ["policy outcome is not safely decidable"])
    end

    def verify_binding(approval, request, now)
      return {valid: false, errors: ["approval envelope missing"]} unless approval.is_a?(Hash)
      fields = {
        "task_digest" => request["task_digest"], "operation" => request["operation"],
        "target_resource" => request["target_resource"], "environment" => request["environment"],
        "requested_scopes" => request["requested_scopes"]
      }
      errors = fields.filter_map { |key, value| "approval binding mismatch: #{key}" unless approval[key] == value }
      begin
        issued = Time.iso8601(approval.fetch("issued_at")).utc
        expires = Time.iso8601(approval.fetch("expires_at")).utc
        errors << "approval issued in future" if issued > now
        errors << "approval expired or invalid interval" unless expires > now && expires > issued
      rescue StandardError
        errors << "approval timestamps invalid"
      end
      errors << "approval actor reference missing" if approval["actor_ref"].to_s.empty?
      errors << "approval nonce missing or too short" unless approval["nonce"].is_a?(String) && approval["nonce"].length >= 16
      {valid: errors.empty?, errors: errors}
    end

    def decision(status, reasons, approval_binding_valid: false)
      {"schema_version"=>"1.0","status"=>status,"reasons"=>reasons,
       "approval_binding_valid"=>approval_binding_valid,"identity_authenticated"=>false,
       "signature_verified"=>false,"nonce_consumed"=>false,"authority_granted"=>false,
       "execution"=>"not_executed","provider_mutations"=>false}
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse(STDIN.read)
    puts JSON.pretty_generate(ACAT::PolicyGateway.evaluate(input))
  rescue StandardError => e
    warn "invalid input: #{e.class}"
    exit 2
  end
end
