#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "set"

module ACAT
  module CrossSatelliteBenchmark
    module_function

    LABELS = %w[supported refuted conflict insufficient].freeze

    def canonical(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |k, h| h[k] = canonical(value[k]) }
      when Array then value.map { |v| canonical(v) }
      else value
      end
    end

    def digest(value)
      "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(value)))}"
    end

    def ratio(n, d)
      d.zero? ? nil : n.to_f / d
    end

    def evaluate(input)
      reasons = []
      quarantine = []
      manifest = input["manifest"].is_a?(Hash) ? input["manifest"] : {}
      cases = input["cases"].is_a?(Array) ? input["cases"] : []
      quarantine << "benchmark_id_missing" if manifest["benchmark_id"].to_s.empty?
      quarantine << "dataset_digest_invalid" unless manifest["dataset_digest"].to_s.match?(/\Asha256:[0-9a-f]{64}\z/)
      quarantine << "policy_version_missing" if manifest["policy_version"].to_s.empty?
      quarantine << "evaluation_time_missing" if manifest["evaluation_time"].to_s.empty?
      reasons << "label_provenance_missing" if manifest["label_provenance"].to_s.empty?
      reasons << "independent_review_missing" unless manifest["independent_review"] == true
      reasons << "minimum_case_count_not_met" if cases.length < (manifest["minimum_cases"].is_a?(Integer) ? manifest["minimum_cases"] : 5)
      ids = Set.new
      normalized = []
      cases.each do |item|
        unless item.is_a?(Hash) && item["case_id"].is_a?(String) && !item["case_id"].empty?
          quarantine << "case_identity_invalid"
          next
        end
        quarantine << "duplicate_case_id:#{item["case_id"]}" unless ids.add?(item["case_id"])
        gold, predicted, probability = item.values_at("gold_label", "predicted_label", "conflict_probability")
        quarantine << "invalid_gold_label:#{item["case_id"]}" unless LABELS.include?(gold)
        quarantine << "invalid_predicted_label:#{item["case_id"]}" unless LABELS.include?(predicted)
        unless probability.is_a?(Numeric) && probability.finite? && probability >= 0.0 && probability <= 1.0
          quarantine << "invalid_conflict_probability:#{item["case_id"]}"
        end
        reasons << "case_label_source_missing:#{item["case_id"]}" if item["label_source"].to_s.empty?
        reasons << "case_reviewer_missing:#{item["case_id"]}" if item["reviewer_id"].to_s.empty?
        sources = item["source_ids"].is_a?(Array) ? item["source_ids"].select { |s| s.is_a?(String) && !s.empty? }.uniq : []
        reasons << "case_sources_missing:#{item["case_id"]}" if sources.empty?
        normalized << { "gold" => gold, "predicted" => predicted, "conflict_probability" => probability, "sources" => sources } if LABELS.include?(gold) && LABELS.include?(predicted) && probability.is_a?(Numeric) && probability.finite? && probability.between?(0.0, 1.0)
      end
      valid = normalized.length
      correct = normalized.count { |c| c["gold"] == c["predicted"] }
      tp = normalized.count { |c| c["gold"] == "conflict" && c["predicted"] == "conflict" }
      fp = normalized.count { |c| c["gold"] != "conflict" && c["predicted"] == "conflict" }
      fn = normalized.count { |c| c["gold"] == "conflict" && c["predicted"] != "conflict" }
      precision = ratio(tp, tp + fp)
      recall = ratio(tp, tp + fn)
      f1 = precision.nil? || recall.nil? || precision + recall == 0 ? nil : 2 * precision * recall / (precision + recall)
      brier = valid.zero? ? nil : normalized.sum { |c| (c["conflict_probability"] - (c["gold"] == "conflict" ? 1.0 : 0.0))**2 } / valid
      bins_count = manifest["calibration_bins"].is_a?(Integer) && manifest["calibration_bins"].between?(2, 20) ? manifest["calibration_bins"] : 10
      bins = Array.new(bins_count) { |i| { "bin" => i, "count" => 0, "mean_confidence" => 0.0, "observed_conflict_rate" => 0.0 } }
      normalized.each do |c|
        idx = [ (c["conflict_probability"] * bins_count).floor, bins_count - 1 ].min
        bins[idx]["count"] += 1
        bins[idx]["mean_confidence"] += c["conflict_probability"]
        bins[idx]["observed_conflict_rate"] += (c["gold"] == "conflict" ? 1.0 : 0.0)
      end
      bins.each do |bin|
        next if bin["count"].zero?
        bin["mean_confidence"] /= bin["count"]
        bin["observed_conflict_rate"] /= bin["count"]
      end
      ece = valid.zero? ? nil : bins.sum { |b| b["count"] * (b["mean_confidence"] - b["observed_conflict_rate"]).abs } / valid
      source_sets = normalized.map { |c| c["sources"].to_set }
      pairs = []
      source_sets.each_with_index do |a, i|
        ((i + 1)...source_sets.length).each do |j|
          b = source_sets[j]
          union = a | b
          pairs << (union.empty? ? 0.0 : (a & b).length.to_f / union.length)
        end
      end
      overlap = pairs.empty? ? nil : pairs.sum / pairs.length
      metrics = {
        "case_count" => cases.length, "valid_case_count" => valid,
        "accuracy" => ratio(correct, valid),
        "conflict_precision" => precision, "conflict_recall" => recall, "conflict_f1" => f1,
        "conflict_brier_score" => brier, "expected_calibration_error" => ece,
        "mean_pairwise_source_jaccard_overlap" => overlap,
        "calibration_bins" => bins
      }
      decision = if quarantine.any?
        "quarantine"
      elsif reasons.any? || valid != cases.length
        "hold"
      else
        "benchmark_valid_for_review"
      end
      report = {
        "schema" => "acat.cross-satellite-benchmark-report", "version" => 1,
        "benchmark_id" => manifest["benchmark_id"], "decision" => decision,
        "metrics" => metrics, "reasons" => reasons.uniq.sort, "quarantine_reasons" => quarantine.uniq.sort,
        "interpretation" => {
          "source_overlap_is_dependence_warning_not_independence_proof" => true,
          "metrics_are_sample_descriptive_not_future_guarantees" => true,
          "null_metrics_mean_denominator_unavailable" => true
        },
        "authority" => {
          "model_updated" => false, "trust_changed" => false, "skill_promoted" => false,
          "route_selected" => false, "authority_transferred" => false, "human_review_required" => true
        }
      }
      report["report_digest"] = digest(report)
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  puts JSON.pretty_generate(ACAT::CrossSatelliteBenchmark.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end
