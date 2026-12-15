# frozen_string_literal: true
require "json"
require "digest"
module ACAT
 module AdaptiveCognitiveOrchestration
  LEVELS=%w[public internal confidential restricted].freeze
  module_function
  def canonical(v)
   case v
   when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])}
   when Array then v.map{|x|canonical(x)}
   else v end
  end
  def digest(v); "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}"; end
  def valid_digest?(v); v.is_a?(String)&&v.match?(/\Asha256:[0-9a-f]{64}\z/); end
  def report(id,decision,order,proposals,holds,errors)
   r={"schema"=>"acat.adaptive-cognitive-orchestration-report","version"=>1,"orchestration_id"=>id,
    "decision"=>decision,"dependency_order"=>order,"route_proposals"=>proposals.sort_by{|x|x["task_id"]},
    "holds"=>holds.uniq.sort,"quarantine_reasons"=>errors.uniq.sort,
    "authority"=>{"route_changed"=>false,"provider_invoked"=>false,"task_dispatched"=>false,"event_dispatched"=>false,
     "memory_written"=>false,"database_written"=>false,"credentials_accessed"=>false,"trust_changed"=>false,
     "permissions_changed"=>false,"budget_changed"=>false,"production_mutation"=>false,"execution_authorized"=>false,
     "human_approval_required"=>true},
    "limitations"=>["offline route proposal only; no model/provider is invoked",
     "benchmark, health and trust digests are references and are not reverified by this evaluator",
     "declared capabilities and classifications do not prove runtime isolation",
     "Pareto uniqueness is not proof of globally optimal routing"]}
   r["report_digest"]=digest(r);r
  end
  def evaluate(input)
   return report(nil,"quarantine",[],[],[],["input_not_object"]) unless input.is_a?(Hash)
   m=input["manifest"].is_a?(Hash) ? input["manifest"] : {}
   tasks=input["tasks"].is_a?(Array) ? input["tasks"] : []
   sats=input["satellites"].is_a?(Array) ? input["satellites"] : []
   errors=[];holds=[];proposals=[]
   id=m["orchestration_id"]
   errors<<"orchestration_id_invalid" unless id.is_a?(String)&&id.match?(/\A[a-zA-Z0-9:_-]{3,120}\z/)
   errors<<"policy_digest_invalid" unless valid_digest?(m["policy_digest"])
   errors<<"idempotency_key_invalid" unless m["idempotency_key"].is_a?(String)&&m["idempotency_key"].match?(/\A[a-zA-Z0-9:_-]{8,180}\z/)
   errors<<"budget_ceiling_invalid" unless m["budget_ceiling"].is_a?(Numeric)&&m["budget_ceiling"]>=0
   errors<<"latency_ceiling_invalid" unless m["latency_ceiling_ms"].is_a?(Integer)&&m["latency_ceiling_ms"]>0
   errors<<"tasks_missing_or_invalid" if tasks.empty?||tasks.any?{|t|!t.is_a?(Hash)}
   errors<<"satellites_invalid" if sats.any?{|s|!s.is_a?(Hash)}
   return report(id,"quarantine",[],[],[],errors) unless errors.empty?
   task_ids=tasks.map{|t|t["task_id"]}
   sat_ids=sats.map{|s|s["satellite_id"]}
   errors<<"duplicate_or_missing_task_id" if task_ids.any?{|x|!x.is_a?(String)||x.empty?}||task_ids.uniq.size!=task_ids.size
   errors<<"duplicate_or_missing_satellite_id" if sat_ids.any?{|x|!x.is_a?(String)||x.empty?}||sat_ids.uniq.size!=sat_ids.size
   tasks.each do |t|
    errors<<"task_capabilities_invalid:#{t["task_id"]}" unless t["required_capabilities"].is_a?(Array)&&!t["required_capabilities"].empty?&&t["required_capabilities"].all?{|x|x.is_a?(String)&&!x.empty?}
    errors<<"task_classification_invalid:#{t["task_id"]}" unless LEVELS.include?(t["data_classification"])
    errors<<"task_dependencies_invalid:#{t["task_id"]}" unless t["dependencies"].is_a?(Array)&&t["dependencies"].all?{|x|x.is_a?(String)}&&t["dependencies"].uniq==t["dependencies"]
    errors<<"task_deadline_invalid:#{t["task_id"]}" unless t["deadline_ms"].is_a?(Integer)&&t["deadline_ms"]>0
   end
   sats.each do |s|
    errors<<"satellite_capabilities_invalid:#{s["satellite_id"]}" unless s["capabilities"].is_a?(Array)&&s["capabilities"].all?{|x|x.is_a?(String)}
    errors<<"satellite_classification_invalid:#{s["satellite_id"]}" unless LEVELS.include?(s["max_classification"])
    %w[trust_attestation_digest health_evidence_digest benchmark_digest].each{|k|errors<<"#{k}_invalid:#{s["satellite_id"]}" unless valid_digest?(s[k])}
    errors<<"satellite_quality_invalid:#{s["satellite_id"]}" unless s["quality_score"].is_a?(Numeric)&&s["quality_score"].between?(0,1)
    errors<<"satellite_latency_invalid:#{s["satellite_id"]}" unless s["latency_ms"].is_a?(Integer)&&s["latency_ms"]>0
    errors<<"satellite_cost_invalid:#{s["satellite_id"]}" unless s["cost_units"].is_a?(Numeric)&&s["cost_units"]>=0
   end
   return report(id,"quarantine",[],[],[],errors) unless errors.empty?
   by_id=tasks.to_h{|t|[t["task_id"],t]};state={};order=[]
   visit=lambda do |tid|
    return if state[tid]==:done
    if state[tid]==:visiting;errors<<"dependency_cycle:#{tid}";return;end
    state[tid]=:visiting
    by_id[tid]["dependencies"].each do |dep|
     if !by_id.key?(dep);errors<<"unknown_dependency:#{tid}:#{dep}"
     else visit.call(dep);end
    end
    state[tid]=:done;order<<tid
   end
   tasks.each{|t|visit.call(t["task_id"])}
   return report(id,"quarantine",order,[],[],errors) unless errors.empty?
   cost=0.0;latency=0
   tasks.each do |t|
    level=LEVELS.index(t["data_classification"])
    candidates=sats.select do |s|
     clearance=LEVELS.index(s["max_classification"])
     s["status"]=="active"&&clearance&&clearance>=level&&
      (t["required_capabilities"]-s["capabilities"]).empty?&&
      valid_digest?(s["trust_attestation_digest"])&&valid_digest?(s["health_evidence_digest"])&&valid_digest?(s["benchmark_digest"])
    end
    if candidates.empty?;holds<<"#{t["task_id"]}:no_eligible_satellite";next;end
    dominates=lambda do |a,b|
     weak=a["quality_score"]>=b["quality_score"]&&a["latency_ms"]<=b["latency_ms"]&&a["cost_units"]<=b["cost_units"]
     strict=a["quality_score"]>b["quality_score"]||a["latency_ms"]<b["latency_ms"]||a["cost_units"]<b["cost_units"]
     weak&&strict
    end
    frontier=candidates.reject{|c|candidates.any?{|other|other!=c&&dominates.call(other,c)}}
    if frontier.length!=1;holds<<"#{t["task_id"]}:pareto_frontier_ambiguous";next;end
    s=frontier.first
    if s["latency_ms"]>t["deadline_ms"];holds<<"#{t["task_id"]}:deadline_exceeded";next;end
    cost+=s["cost_units"];latency+=s["latency_ms"]
    proposals<<{"task_id"=>t["task_id"],"satellite_id"=>s["satellite_id"],"dependencies"=>t["dependencies"].sort,
     "capabilities"=>t["required_capabilities"].sort,"data_classification"=>t["data_classification"],
     "trust_attestation_digest"=>s["trust_attestation_digest"],"health_evidence_digest"=>s["health_evidence_digest"],
     "benchmark_digest"=>s["benchmark_digest"],"quality_score"=>s["quality_score"],
     "estimated_latency_ms"=>s["latency_ms"],"estimated_cost_units"=>s["cost_units"],
     "idempotency_key"=>"#{m["idempotency_key"]}:#{t["task_id"]}","status"=>"proposal_only_not_dispatched"}
   end
   holds<<"aggregate_budget_exceeded" if cost>m["budget_ceiling"]
   holds<<"aggregate_latency_exceeded" if latency>m["latency_ceiling_ms"]
   holds<<"incomplete_task_coverage" if proposals.length!=tasks.length
   decision=holds.empty? ? "route_proposal_ready_for_human_review" : "hold"
   report(id,decision,order,proposals,holds,[])
  end
 end
end
if $PROGRAM_NAME==__FILE__
 puts JSON.pretty_generate(ACAT::AdaptiveCognitiveOrchestration.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end
