# frozen_string_literal: true

require "json"
require "digest"
require "time"
require "uri"
require "openssl"
require_relative "acat-satellite-adapter-contract"

module ACAT
  module ControlledAdapterRuntime
    MAX_RESPONSE_BYTES = 256 * 1024
    DEFAULT_TIMEOUT_MS = 8_000
    PROVIDERS = {
      "github" => {
        "host" => "api.github.com",
        "capabilities" => {
          "github.repository.read" => { "method" => "GET", "path" => %r{\A/repos/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\z}, "scope" => "metadata:read" },
          "github.commit.read" => { "method" => "GET", "path" => %r{\A/repos/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/commits/[a-f0-9]{7,64}\z}, "scope" => "contents:read" },
          "github.workflow-runs.read" => { "method" => "GET", "path" => %r{\A/repos/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/actions/runs\?head_sha=[a-f0-9]{40}\z}, "scope" => "actions:read" }
        }
      },
      "cloudflare" => {
        "host" => "api.cloudflare.com",
        "capabilities" => {
          "cloudflare.pages-project.read" => { "method" => "GET", "path" => %r{\A/client/v4/accounts/[a-f0-9]{32}/pages/projects/[a-z0-9-]+\z}, "scope" => "pages:read" },
          "cloudflare.pages-deployments.read" => { "method" => "GET", "path" => %r{\A/client/v4/accounts/[a-f0-9]{32}/pages/projects/[a-z0-9-]+/deployments\z}, "scope" => "pages:read" }
        }
      },
      "supabase" => {
        "host" => "api.supabase.com",
        "capabilities" => {
          "supabase.project.read" => { "method" => "GET", "path" => %r{\A/v1/projects/[a-z0-9]{20}\z}, "scope" => "projects:read" },
          "supabase.migrations.read" => { "method" => "GET", "path" => %r{\A/v1/projects/[a-z0-9]{20}/database/migrations\z}, "scope" => "projects:read" },
          "supabase.functions.read" => { "method" => "GET", "path" => %r{\A/v1/projects/[a-z0-9]{20}/functions\z}, "scope" => "functions:read" }
        }
      }
    }.freeze
    SECRET_VALUE = /(?:Bearer\s+)[A-Za-z0-9._~+\/-]+=*|(?:api[_-]?key|token|secret|password)=([^&\s]+)/i
    TRANSIENT = [408, 425, 429, 500, 502, 503, 504].freeze

    class Bucket
      def initialize(capacity:, refill_per_second:, clock:)
        @capacity, @refill, @clock = capacity, refill_per_second, clock
        @tokens, @updated = capacity.to_f, clock.call
      end

      def take
        now = @clock.call
        elapsed = [now - @updated, 0].max
        @tokens = [@capacity.to_f, @tokens + elapsed * @refill].min
        @updated = now
        return false if @tokens < 1
        @tokens -= 1
        true
      end
    end

    class Circuit
      attr_reader :state
      def initialize(threshold: 3, reset_after: 30, clock:)
        @threshold, @reset_after, @clock = threshold, reset_after, clock
        @failures, @opened_at, @state = 0, nil, "closed"
      end

      def allow?
        if @state == "open" && @clock.call - @opened_at >= @reset_after
          @state = "half_open"
        end
        @state != "open"
      end

      def success
        @failures, @opened_at, @state = 0, nil, "closed"
      end

      def failure
        @failures += 1
        if @failures >= @threshold
          @opened_at, @state = @clock.call, "open"
        end
      end
    end

    module_function

    def plan(manifest:, request:)
      errors = []
      validation = ACAT::SatelliteAdapterContract.validate(manifest)
      errors.concat(validation["errors"].map { |e| "manifest:#{e}" }) unless validation["valid"]
      errors << "manifest_must_remain_disabled" unless manifest.is_a?(Hash) && manifest["enabled"] == false
      errors << "request_must_be_object" unless request.is_a?(Hash)
      return result("rejected", errors) unless errors.empty?

      provider = manifest["provider"]
      provider_config = PROVIDERS[provider]
      errors << "provider_runtime_not_supported" unless provider_config
      capability = request["capability"]
      endpoint = provider_config && provider_config["capabilities"][capability]
      path = request["path"].to_s
      errors << "capability_not_allowlisted" unless endpoint
      errors << "operation_must_be_read" unless request["operation"] == "read"
      errors << "environment_not_allowed" unless %w[development preview staging].include?(request["environment"]) && Array(manifest["environments"]).include?(request["environment"])
      errors << "resource_not_declared" unless Array(manifest["resources"]).include?(request["resource"])
      errors << "resource_path_binding_mismatch" unless resource_path_match?(provider, request["resource"], path)
      errors << "capability_not_declared_in_manifest" unless Array(manifest["capabilities"]).include?(capability)
      errors << "required_scope_not_granted" if endpoint && !Array(manifest["scopes"]).include?(endpoint["scope"])
      errors << "endpoint_path_not_allowlisted" if endpoint && !path.match?(endpoint["path"])
      errors << "caller_headers_not_supported" if request.key?("headers")
      errors << "caller_host_not_supported" if request.key?("host") || request.key?("url")
      return result("rejected", errors) unless errors.empty?

      {
        "status" => "planned",
        "provider" => provider,
        "resource" => request["resource"],
        "capability" => capability,
        "method" => endpoint["method"],
        "host" => provider_config["host"],
        "path" => path,
        "timeout_ms" => [manifest["timeout_ms"], DEFAULT_TIMEOUT_MS].min,
        "max_retries" => [manifest["max_retries"], 2].min,
        "request_digest" => digest({ "provider" => provider, "resource" => request["resource"], "capability" => capability, "method" => endpoint["method"], "host" => provider_config["host"], "path" => path }),
        "authority_granted" => false,
        "execution" => "not_executed",
        "provider_mutations" => false,
        "production_approved" => false
      }
    end

    # Transport is dependency-injected. The runtime never creates a network client.
    # A production transport must be separately reviewed and is not included here.
    def execute(manifest:, request:, transport: nil, mode: "live", bucket: nil, circuit: nil, clock: -> { Time.now.to_f })
      planned = plan(manifest: manifest, request: request)
      return planned unless planned["status"] == "planned"
      return result("rejected", ["unknown_runtime_mode"], planned) unless %w[live synthetic_test].include?(mode)
      return result("rejected", ["adapter_disabled_by_manifest"], planned) if mode == "live" && manifest["enabled"] != true
      return result("not_executed", ["transport_not_configured"], planned) unless transport.respond_to?(:call)
      bucket ||= Bucket.new(capacity: 10, refill_per_second: 1, clock: clock)
      circuit ||= Circuit.new(clock: clock)
      return result("rejected", ["circuit_open"], planned.merge("circuit_state" => circuit.state)) unless circuit.allow?
      return result("rejected", ["rate_limit_exceeded"], planned) unless bucket.take

      attempts = 0
      begin
        loop do
          attempts += 1
          response = transport.call(planned)
          raise "invalid_transport_response" unless response.is_a?(Hash)
          status = response["status"].to_i
          body = response["body"]
          raise "response_body_invalid" unless body.is_a?(Hash) || body.is_a?(Array) || body.is_a?(String)
          encoded = JSON.generate(body)
          return result("rejected", ["response_too_large"], planned) if encoded.bytesize > MAX_RESPONSE_BYTES
          unless status.between?(200, 299)
            circuit.failure
            if TRANSIENT.include?(status) && attempts <= planned["max_retries"]
              next
            end
            return result("degraded", ["provider_http_#{status}"], planned.merge("attempts" => attempts, "circuit_state" => circuit.state))
          end
          circuit.success
          normalized = normalize(body)
          receipt = {
            "provider" => planned["provider"],
            "resource" => planned["resource"],
            "capability" => planned["capability"],
            "observed_at" => Time.at(clock.call).utc.iso8601,
            "request_digest" => planned["request_digest"],
            "payload_digest" => digest(normalized),
            "payload" => normalized,
            "attempts" => attempts
          }
          return result("observed", [], planned.merge("receipt" => receipt, "circuit_state" => circuit.state))
        end
      rescue StandardError => e
        circuit.failure
        result("degraded", ["transport_failure:#{e.class}"], planned.merge("attempts" => attempts, "circuit_state" => circuit.state))
      end
    end


    def resource_path_match?(provider, resource, path)
      case provider
      when "github"
        match = resource.to_s.match(/\\Arepo:([A-Za-z0-9_.-]+\\/[A-Za-z0-9_.-]+)\\z/)
        match && (path == "repos/#{match[1]}" || path.start_with?("repos/#{match[1]}/"))
      when "cloudflare"
        match = resource.to_s.match(/\\Apages:([a-f0-9]{32}\\/[a-z0-9-]+)\\z/)
        base = match && "/client/v4/accounts/#{match[1].split("/").first}/pages/projects/#{match[1].split("/").last}"
        match && [base, "#{base}/deployments"].include?(path)
      when "supabase"
        match = resource.to_s.match(/\\Aproject:([a-z0-9]{20})\\z/)
        match && path.start_with?("/v1/projects/#{match[1]}")
      else
        false
      end
    end

    def normalize(value)
      case value
      when Hash
        value.each_with_object({}) do |(key, child), output|
          next if key.to_s.match?(/token|secret|password|authorization|api[_-]?key|private[_-]?key/i)
          output[key.to_s] = normalize(child)
        end
      when Array then value.first(100).map { |child| normalize(child) }
      when String
        value.gsub(SECRET_VALUE, "[REDACTED]").byteslice(0, 4096)
      when Numeric, TrueClass, FalseClass, NilClass then value
      else "[OMITTED]"
      end
    end

    def digest(value)
      Digest::SHA256.hexdigest(JSON.generate(canonical(value)))
    end

    def canonical(value)
      case value
      when Hash then value.keys.sort.to_h { |key| [key, canonical(value[key])] }
      when Array then value.map { |child| canonical(child) }
      else value
      end
    end

    def result(status, errors, extra = {})
      {
        "schema_version" => "1.0",
        "status" => status,
        "errors" => errors.uniq.sort,
        "authority_granted" => false,
        "execution" => status == "observed" ? "synthetic_transport_only" : "not_executed",
        "provider_mutations" => false,
        "production_approved" => false
      }.tap { |base| base.merge!(extra) if extra.is_a?(Hash); base["status"] = status; base["errors"] = errors.uniq.sort; base["authority_granted"] = false; base["execution"] = status == "observed" ? "synthetic_transport_only" : "not_executed"; base["provider_mutations"] = false; base["production_approved"] = false }
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse(STDIN.read)
    output = ACAT::ControlledAdapterRuntime.plan(manifest: input["manifest"], request: input["request"])
    puts JSON.pretty_generate(output)
    exit(output["status"] == "planned" ? 0 : 1)
  rescue StandardError => e
    warn "invalid input: #{e.class}"
    exit 2
  end
end
