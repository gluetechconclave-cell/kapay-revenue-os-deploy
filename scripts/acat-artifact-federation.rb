#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "pathname"

module ACAT
  module ArtifactFederation
    VERSION = "1.0.0"
    module_function

    def build_manifest(root:, artifact_label: "artifact", source_commit:)
      base = File.realpath(root)
      raise ArgumentError, "source_commit must be a full 40- or 64-character hex digest" unless source_commit.to_s.match?(/\A(?:[0-9a-f]{40}|[0-9a-f]{64})\z/i)
      entries = []
      walk = lambda do |directory|
        Dir.children(directory).sort.each do |name|
          full = File.join(directory, name)
          stat = File.lstat(full)
          raise ArgumentError, "symlinks are not allowed: #{full}" if stat.symlink?
          if stat.directory?
            walk.call(full)
          elsif stat.file?
            relative = Pathname.new(full).relative_path_from(Pathname.new(base)).to_s
            raise ArgumentError, "unsafe relative path" if relative.start_with?("../") || relative == ".." || relative.start_with?("/")
            entries << {
              "path" => relative,
              "size_bytes" => stat.size,
              "sha256" => Digest::SHA256.file(full).hexdigest
            }
          else
            raise ArgumentError, "unsupported filesystem object: #{full}"
          end
        end
      end
      walk.call(base)
      entries.sort_by! { |entry| entry["path"].b }
      payload = {
        "contract" => "acat.artifact_manifest",
        "version" => VERSION,
        "artifact_label" => artifact_label,
        "source_commit" => source_commit.downcase,
        "file_count" => entries.length,
        "total_size_bytes" => entries.sum { |entry| entry["size_bytes"] },
        "files" => entries
      }
      digest_payload = payload.reject { |key, _| key == "artifact_label" }
      payload["manifest_sha256"] = Digest::SHA256.hexdigest(canonical_json(digest_payload))
      payload
    end

    def validate_manifest(manifest)
      raise ArgumentError, "manifest must be an object" unless manifest.is_a?(Hash)
      required = %w[contract version artifact_label source_commit file_count total_size_bytes files manifest_sha256]
      missing = required - manifest.keys
      raise ArgumentError, "missing fields: #{missing.join(", ")}" unless missing.empty?
      raise ArgumentError, "unsupported contract" unless manifest["contract"] == "acat.artifact_manifest" && manifest["version"] == VERSION
      raise ArgumentError, "files must be an array" unless manifest["files"].is_a?(Array)
      seen = {}
      manifest["files"].each do |file|
        raise ArgumentError, "invalid file entry" unless file.is_a?(Hash) && file["path"].is_a?(String) && file["size_bytes"].is_a?(Integer) && file["size_bytes"] >= 0 && file["sha256"].to_s.match?(/\A[0-9a-f]{64}\z/)
        path = file["path"]
        raise ArgumentError, "unsafe path" if path.empty? || path.start_with?("/", "../") || path.split("/").include?("..") || path.split("/").include?(".")
        raise ArgumentError, "duplicate path" if seen[path]
        seen[path] = true
      end
      raise ArgumentError, "file_count mismatch" unless manifest["file_count"] == manifest["files"].length
      raise ArgumentError, "total_size_bytes mismatch" unless manifest["total_size_bytes"] == manifest["files"].sum { |f| f["size_bytes"] }
      supplied = manifest["manifest_sha256"]
      unsigned = manifest.reject { |key, _| %w[manifest_sha256 artifact_label].include?(key) }
      expected = Digest::SHA256.hexdigest(canonical_json(unsigned))
      raise ArgumentError, "manifest digest mismatch" unless supplied == expected
      true
    end

    def compare_manifests(manifests)
      raise ArgumentError, "manifests must be a non-empty object" unless manifests.is_a?(Hash) && !manifests.empty?
      normalized = manifests.sort.to_h
      normalized.each_value { |manifest| validate_manifest(manifest) }
      digests = normalized.transform_values { |manifest| manifest["manifest_sha256"] }
      equal = digests.values.uniq.length == 1
      {
        "contract" => "acat.artifact_federation_comparison",
        "version" => VERSION,
        "status" => equal ? "identical" : "drift_detected",
        "candidate_digests" => digests,
        "differences" => equal ? [] : diff_manifests(normalized),
        "release_eligible" => equal,
        "safety" => {
          "provider_invocation" => false,
          "credentials_read" => false,
          "deployment_performed" => false,
          "production_mutated" => false
        }
      }
    end

    def diff_manifests(manifests)
      paths = manifests.values.flat_map { |m| m["files"].map { |f| f["path"] } }.uniq.sort
      paths.filter_map do |path|
        values = manifests.transform_values do |manifest|
          entry = manifest["files"].find { |f| f["path"] == path }
          entry && { "size_bytes" => entry["size_bytes"], "sha256" => entry["sha256"] }
        end
        { "path" => path, "candidates" => values } if values.values.uniq.length > 1
      end
    end

    def canonical_json(value)
      case value
      when Hash
        "{" + value.keys.sort.map { |key| JSON.generate(key.to_s) + ":" + canonical_json(value[key]) }.join(",") + "}"
      when Array
        "[" + value.map { |item| canonical_json(item) }.join(",") + "]"
      else
        JSON.generate(value)
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    command = ARGV.shift
    case command
    when "manifest"
      root = ARGV.shift or raise ArgumentError, "usage: manifest ROOT SOURCE_COMMIT [LABEL]"
      commit = ARGV.shift or raise ArgumentError, "SOURCE_COMMIT is required"
      label = ARGV.shift || "artifact"
      puts JSON.pretty_generate(ACAT::ArtifactFederation.build_manifest(root: root, source_commit: commit, artifact_label: label))
    when "compare"
      manifests = JSON.parse(STDIN.read)
      puts JSON.pretty_generate(ACAT::ArtifactFederation.compare_manifests(manifests))
    else
      raise ArgumentError, "commands: manifest | compare"
    end
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end
