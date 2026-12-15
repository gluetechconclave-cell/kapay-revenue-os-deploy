# frozen_string_literal: true
require "json"
require "digest"
require "set"
module ACAT
 module FederatedCognitiveOrchestration
  CLASSIFICATIONS=%w[public internal confidential restricted].freeze
  module_function
  def canonical(v)
   case v
   when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])}
   when Array then v.map{|x|canonical(x)}
   else v end
  end
  def digest(v);"sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}";end
  def valid_digest?(v);v.is_a?(String)&&v.match?(/\Asha256:[0-9a-f]{64}\z/);end
  def report(decision,id,order,proposals,holds,bad)
   r={"schema"=>"acat.federated-cognitive-orchestration-report","version"=>1,"orchestration_id"=>id,
    "decision"=>decision,"execution_order"=>order,"route_proposals"=>proposals.sort_by{|x|x["task_id"]},
    "holds"=>holds.uniq.sort,"quarantine_reasons"=>bad.uniq.sort,
    "authority"=>{"task_dispatched"=>false,"provider_invoked"=>false,"event_dispatched"=>false,
     "memory_written"=>false,"database_written"=>false,"runtime_route_changed"=>false,
     "trust_changed"=>false,"permissions_changed"=>false,"budget_changed"=>false,
     "production_mutation"=>false,"execution_authorized"=>false,"human_review_required"=>true},
    "limitations"=>["offline deterministic route proposal only","trust and health attestations are digest references, not reverified here",
     "declared capability and classification are not proof of runtime isolation","no dispatch, reservation or provider invocation"]}
   r["report_digest"]=digest(r);r
  end
  def topological(tasks,by_id,bad)
   state={};order=[]
   visit=lambda do |id|
    return if state[id]==:done
    if state[id]==:visiting;bad<<"dependency_cycle:#{id}";return;end
    state[id]=:visiting
    (by_id[id]["dependencies"].is_a?(Array) ? by_id[id]["dependencies"] : []).each do |dep|
     if !by_id.key?(dep);bad<<"unknown_dependency:#{id}:#{dep}"
     else visit.call(dep);end
    end
    state[id]=:done;order<<id
   end
   tasks.each{|t|visit.call(t["task_id"]) if t.is_a?(Hash)&&t["task_id"].is_a?(String)&&by_id.key?(t["task_id"])}
   order.uniq
  end
  def dominates?(a,b)
   no_worse=a["quality_score"]>=b["quality_score"]&&a["latency_ms"]<=b["latency_ms"]&&a["cost_units"]<=b["cost_units"]
   strictly=a["quality_score"]>b["quality_score"]||a["latency_ms"]<b["latency_ms"]||a["cost_units"]<b["cost_units"]
   no_worse&&strictly
  end
  def evaluate(input)
   return report("quarantine",nil,[],[],[],["input_not_object"]) unless input.is_a?(Hash)
   m=input["manifest"].is_a?(Hash) ? input["manifest"] : {}
   tasks=input["tasks"].is_a?(Array) ? input["tasks"] : []
   sats=input["satellites"].is_a?(Array) ? input["satellites"] : []
   bad=[];holds=[];proposals=[];id=m["orchestration_id"]
   bad<<"orchestration_id_missing" unless id.is_a?(String)&&!id.empty?
   bad<<"policy_digest_invalid" unless valid_digest?(m["policy_digest"])
   bad<<"idempotency_key_missing" unless m["idempotency_key"].is_a?(String)&&m["idempotency_key"].match?(/\A[a-zA-Z0-9:_-]{8,180}\z/)
   bad<<"budget_ceiling_invalid" unless m["budget_ceiling"].is_a?(Numeric)&&m["budget_ceiling"]>=0
   bad<<"max_latency_invalid" unless m["max_latency_ms"].is_a?(Integer)&&m["max_latency_ms"]>=1
   bad<<"tasks_missing" if tasks.empty?
   task_ids=tasks.map{|t|t.is_a?(Hash) ? t["task_id"] : nil}
   bad<<"task_ids_invalid_or_duplicate" if task_ids.any?{|x|!x.is_a?(String)||x.empty?}||task_ids.uniq.length!=task_ids.length
   sat_ids=sats.map{|s|s.is_a?(Hash) ? s["satellite_id"] : nil}
   bad<<"satellite_ids_invalid_or_duplicate" if sat_ids.any?{|x|!x.is_a?(String)||x.empty?}||sat_ids.uniq.length!=sat_ids.length
   by_id=tasks.select{|t|t.is_a?(Hash)&&t["task_id"].is_a?(String)}.to_h{|t|[t["task_id"],t]}
   tasks.each do |t|
    next unless t.is_a?(Hash)
    bad<<"task_capabilities_invalid:#{t["task_id"]}" unless t["required_capabilities"].is_a?(Array)&&!t["required_capabilities"].empty?&&t["required_capabilities"].all?{|x|x.is_a?(String)&&!x.empty?}
    bad<<"task_classification_invalid:#{t["task_id"]}" unless CLASSIFICATIONS.include?(t["data_classification"])
    deps=t["dependencies"];bad<<"task_dependencies_invalid:#{t["task_id"]}" unless deps.is_a?(Array)&&deps.uniq.length==deps.length
    bad<<"task_deadline_invalid:#{t["task_id"]}" unless t["deadline_ms"].is_a?(Integer)&&t["deadline_ms"]>=1
   end
   sats.each do |s|
    next unless s.is_a?(Hash)
    bad<<"satellite_capabilities_invalid:#{s["satellite_id"]}" unless s["capabilities"].is_a?(Array)&&s["capabilities"].all?{|x|x.is_a?(String)}
    bad<<"satellite_classification_invalid:#{s["satellite_id"]}" unless CLASSIFICATIONS.include?(s["max_classification"])
    bad<<"satellite_trust_digest_invalid:#{s["satellite_id"]}" unless valid_digest?(s["trust_attestation_digest"])
    bad<<"satellite_health_digest_invalid:#{s["satellite_id"]}" unless valid_digest?(s["health_evidence_digest"])
    bad<<"satellite_benchmark_digest_invalid:#{s["satellite_id"]}" unless valid_digest?(s["benchmark_report_digest"])
    bad<<"satellite_quality_invalid:#{s["satellite_id"]}" unless s["quality_score"].is_a?(Numeric)&&s["quality_score"].between?(0.0,1.0)
    bad<<"satellite_latency_invalid:#{s["satellite_id"]}" unless s["latency_ms"].is_a?(Integer)&&s["latency_ms"]>=1
    bad<<"satellite_cost_invalid:#{s["satellite_id"]}" unless s["cost_units"].is_a?(Numeric)&&s["cost_units"]>=0
   end
   order=topological(tasks,by_id,bad)
   CLASSIFICATIONS # fixed classification lattice; no user-controlled reordering
   total_cost=0;total_latency=0
   tasks.each do |t|
    next unless t.is_a?(Hash)&&by_id[t["task_id"]]
    required=t["required_capabilities"].is_a?(Array) ? t["required_capabilities"] : []
    level=CLASSIFICATIONS.index(t["data_classification"])
    candidates=sats.select do |s|
     next false unless s.is_a?(Hash)&&s["status"]=="active"
     cap=s["capabilities"].is_a?(Array) ? s["capabilities"] : []
     clearance=CLASSIFICATIONS.index(s["max_classification"])
     level&&clearance&&clearance>=level&& (required-cap).empty? &&
      valid_digest?(s["trust_attestation_digest"])&&valid_digest?(s["health_evidence_digest"])&&valid_digest?(s["benchmark_report_digest"])&&
      s["quality_score"].is_a?(Numeric)&&s["quality_score"].between?(0.0,1.0)&&s["latency_ms"].is_a?(Integer)&&s["latency_ms"]>0&&
      s["cost_units"].is_a?(Numeric)&&s["cost_units"]>=0
    end
    if candidates.empty?
     holds<<"#{t["task_id"]}:no_eligible_satellite";next
    end
    frontier=candidates.reject{|candidate|candidates.any?{|other|other!=candidate&&dominates?(other,candidate)}}
    if frontier.length!=1
     holds<<"#{t["task_id"]}:pareto_frontier_ambiguous";next
    end
    s=frontier.first
    if s["latency_ms"]>t["deadline_ms"]
     holds<<"#{t["task_id"]}:candidate_exceeds_task_deadline";next
    end
    total_cost+=s["cost_units"];total_latency+=s["latency_ms"]
    proposals<<{"task_id"=>t["task_id"],"satellite_id"=>s["satellite_id"],"dependencies"=>(t["dependencies"]||[]).sort,
     "required_capabilities"=>required.sort,"data_classification"=>t["data_classification"],
     "trust_attestation_digest"=>s["trust_attestation_digest"],"health_evidence_digest"=>s["health_evidence_digest"],
     "benchmark_report_digest"=>s["benchmark_report_digest"],"quality_score"=>s["quality_score"],
     "estimated_latency_ms"=>s["latency_ms"],"estimated_cost_units"=>s["cost_units"],
     "idempotency_key"=>"#{m["idempotency_key"]}:#{t["task_id"]}","status"=>"proposal_only_not_dispatched"}
   end
   holds<<"aggregate_budget_exceeded" if total_cost>m["budget_ceiling"].to_f
   holds<<"aggregate_latency_exceeded" if total_latency>m["max_latency_ms"].to_i
   holds<<"incomplete_task_coverage" if proposals.length!=tasks.length
   decision=bad.any? ? "quarantine" : (holds.any? ? "hold" : "route_proposal_ready_for_human_review")
   report(decision,id,order,proposals,holds,bad)
  end
 end
end
if $PROGRAM_NAME==__FILE__
 puts JSON.pretty_generate(ACAT::FederatedCognitiveOrchestration.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end
