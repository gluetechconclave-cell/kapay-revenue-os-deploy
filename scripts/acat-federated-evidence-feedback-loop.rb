# frozen_string_literal: true
require "json"
require "digest"
require "set"
module ACAT
 module FederatedEvidenceFeedbackLoop
  DISPOSITIONS=%w[support refute insufficient].freeze
  module_function
  def canonical(v);case v;when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])};when Array then v.map{|x|canonical(x)};else v end;end
  def digest(v);"sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}";end
  def valid_digest?(v);v.is_a?(String)&&v.match?(/\Asha256:[0-9a-f]{64}\z/);end
  def report(decision,m,claims,holds,bad)
   r={"schema"=>"acat.federated-evidence-feedback-report","version"=>1,"feedback_batch_id"=>m["feedback_batch_id"],"decision"=>decision,
    "claim_reviews"=>claims.sort_by{|x|x["claim_id"]},"holds"=>holds.uniq.sort,"quarantine_reasons"=>bad.uniq.sort,
    "interpretation"=>{"candidate_is_not_accepted_knowledge"=>true,"satellite_diversity_does_not_prove_organizational_independence"=>true,
     "attestation_references_are_not_reverified"=>true,"conflict_is_not_resolved_by_majority_vote"=>true},
    "authority"=>{"memory_written"=>false,"knowledge_promoted"=>false,"trust_changed"=>false,"permissions_changed"=>false,
     "runtime_route_changed"=>false,"provider_invoked"=>false,"event_dispatched"=>false,"database_written"=>false,
     "production_mutation"=>false,"human_review_required"=>true},
    "limitations"=>["offline structural reconciliation only","upstream trust/privacy attestations are referenced, not reverified",
     "source IDs and reviewer identities are supplied claims","no truth determination or automatic knowledge promotion"]}
   r["report_digest"]=digest(r);r
  end
  def evaluate(input)
   return report("quarantine",{},[],[],["input_not_object"]) unless input.is_a?(Hash)
   m=input["manifest"].is_a?(Hash) ? input["manifest"] : {};events=input["feedback_events"].is_a?(Array) ? input["feedback_events"] : []
   claims=m["claim_ids"].is_a?(Array) ? m["claim_ids"] : [];satellites=m["satellite_ids"].is_a?(Array) ? m["satellite_ids"] : []
   holds=[];bad=[]
   bad<<"feedback_batch_id_missing" unless m["feedback_batch_id"].is_a?(String)&&!m["feedback_batch_id"].empty?
   bad<<"manifest_digest_invalid" unless valid_digest?(m["manifest_digest"])
   bad<<"policy_version_missing" unless m["policy_version"].is_a?(String)&&!m["policy_version"].empty?
   bad<<"claim_registry_invalid" if claims.empty?||claims.uniq.length!=claims.length||claims.any?{|x|!x.is_a?(String)||x.empty?}
   bad<<"satellite_registry_invalid" if satellites.empty?||satellites.uniq.length!=satellites.length||satellites.any?{|x|!x.is_a?(String)||x.empty?}
   floors={"minimum_events_per_claim"=>m["minimum_events_per_claim"],"minimum_distinct_sources"=>m["minimum_distinct_sources"],"minimum_distinct_satellites"=>m["minimum_distinct_satellites"]}
   floors.each{|k,v|bad<<"#{k}_invalid" unless v.is_a?(Integer)&&v>=1}
   ids=Set.new;seqs=Set.new;rows=[]
   events.each do |e|
    unless e.is_a?(Hash)&&e["event_id"].is_a?(String)&&!e["event_id"].empty?;bad<<"event_identity_invalid";next;end
    id=e["event_id"];bad<<"duplicate_event_id:#{id}" if ids.include?(id);ids.add(id)
    c=e["claim_id"];s=e["satellite_id"];n=e["sequence"];d=e["disposition"]
    bad<<"unknown_claim:#{id}" unless claims.include?(c);bad<<"unknown_satellite:#{id}" unless satellites.include?(s)
    bad<<"invalid_sequence:#{id}" unless n.is_a?(Integer)&&n>=1
    bad<<"invalid_disposition:#{id}" unless DISPOSITIONS.include?(d)
    if n.is_a?(Integer)&&n>=1&&s.is_a?(String);k=[s,n];bad<<"duplicate_satellite_sequence:#{s}:#{n}" if seqs.include?(k);seqs.add(k);end
    bad<<"evidence_digest_invalid:#{id}" unless valid_digest?(e["evidence_digest"])
    bad<<"trust_report_digest_invalid:#{id}" unless valid_digest?(e["trust_report_digest"])
    bad<<"privacy_report_digest_invalid:#{id}" unless valid_digest?(e["privacy_report_digest"])
    src=e["source_ids"];holds<<"source_provenance_missing:#{id}" unless src.is_a?(Array)&&!src.empty?&&src.all?{|x|x.is_a?(String)&&!x.empty?}
    reviewer=e["reviewer_id"];holds<<"independent_reviewer_missing:#{id}" unless reviewer.is_a?(String)&&!reviewer.empty?&&e["independent_review"]==true
    conf=e["confidence"];bad<<"invalid_confidence:#{id}" unless conf.is_a?(Numeric)&&conf.finite?&&conf.between?(0.0,1.0)
    if claims.include?(c)&&satellites.include?(s)&&DISPOSITIONS.include?(d)&&n.is_a?(Integer)&&n>=1&&valid_digest?(e["evidence_digest"])&&valid_digest?(e["trust_report_digest"])&&valid_digest?(e["privacy_report_digest"])&&conf.is_a?(Numeric)&&conf.finite?&&conf.between?(0.0,1.0)
     rows<<{"event_id"=>id,"claim_id"=>c,"satellite_id"=>s,"sequence"=>n,"disposition"=>d,"evidence_digest"=>e["evidence_digest"],
      "trust_report_digest"=>e["trust_report_digest"],"privacy_report_digest"=>e["privacy_report_digest"],
      "source_ids"=>src.is_a?(Array) ? src : [],"reviewer_id"=>reviewer,"independent_review"=>e["independent_review"]==true,"confidence"=>conf}
    end
   end
   out=[]
   claims.each do |c|
    g=rows.select{|r|r["claim_id"]==c};ds=g.map{|r|r["disposition"]}.uniq.sort
    sources=g.flat_map{|r|r["source_ids"]}.uniq.sort;sats=g.map{|r|r["satellite_id"]}.uniq.sort
    reviewers=g.select{|r|r["independent_review"]}.map{|r|r["reviewer_id"]}.compact.uniq.sort;h=[]
    h<<"minimum_feedback_events_not_met" if g.length<floors["minimum_events_per_claim"].to_i
    h<<"minimum_distinct_sources_not_met" if sources.length<floors["minimum_distinct_sources"].to_i
    h<<"minimum_distinct_satellites_not_met" if sats.length<floors["minimum_distinct_satellites"].to_i
    h<<"independent_review_quorum_not_met" if reviewers.length<2
    h<<"conflicting_feedback_requires_semantic_review" if ds.include?("support")&&ds.include?("refute")
    h<<"insufficient_evidence_present" if ds.include?("insufficient")
    h<<"no_consistent_feedback_disposition" if ds.empty?
    holds.concat(h.map{|x|"#{c}:#{x}"})
    candidate=h.empty?&&ds.length==1 ? ds.first : nil
    out<<{"claim_id"=>c,"feedback_event_count"=>g.length,"dispositions"=>ds,"distinct_source_ids"=>sources,"satellite_ids"=>sats,
     "reviewer_ids"=>reviewers,"candidate_disposition_for_knowledge_review"=>candidate,"holds"=>h,
     "evidence_digests"=>g.map{|r|r["evidence_digest"]}.uniq.sort}
   end
   decision=bad.any? ? "quarantine" : (holds.any? ? "hold" : "feedback_coherent_for_human_knowledge_review")
   report(decision,m,out,holds,bad)
  end
 end
end
if $PROGRAM_NAME==__FILE__
 puts JSON.pretty_generate(ACAT::FederatedEvidenceFeedbackLoop.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end
