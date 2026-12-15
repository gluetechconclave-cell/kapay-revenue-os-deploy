#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATFederatedCognitiveMesh
  DIGEST=/\Asha256:[0-9a-f]{64}\z/i
  CLASSES=%w[public internal confidential restricted].freeze
  RELATIONS=%w[supports refutes contextualizes].freeze
  VERDICTS=%w[accept reject uncertain].freeze
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def report(decision,holds,quarantine,stats)
    body={"schema"=>"acat.federated-cognitive-mesh-report","version"=>1,"decision"=>decision,
      "holds"=>holds.uniq.sort,"quarantine_reasons"=>quarantine.uniq.sort,"statistics"=>stats,
      "authority"=>{"network_accessed"=>false,"provider_invoked"=>false,"task_dispatched"=>false,
      "memory_written"=>false,"database_written"=>false,"route_changed"=>false,"policy_changed"=>false,
      "trust_changed"=>false,"permissions_changed"=>false,"budget_changed"=>false,"human_review_required"=>true}}
    body["report_digest"]="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(body)))
    body
  end
  def evaluate(x)
    h=[];q=[]
    return report("quarantine",[],["invalid_contract_schema"],{}) unless x.is_a?(Hash)&&x["schema"]=="acat.federated-cognitive-mesh"&&x["version"]==1
    ps=x["proposals"];rs=x["reviews"]
    return report("quarantine",[],["proposals_and_reviews_must_be_arrays"],{}) unless ps.is_a?(Array)&&rs.is_a?(Array)
    h<<"human_review_must_remain_required" unless x["human_review_required"]==true
    ceiling=x["classification_ceiling"];q<<"invalid_classification_ceiling" unless CLASSES.include?(ceiling)
    ids=ps.map{|p|p.is_a?(Hash) ? p["proposal_id"] : nil}
    q<<"duplicate_or_missing_proposal_id" if ids.any?{|v|!v.is_a?(String)||v.empty?}||ids.uniq.length!=ids.length
    sats=ps.map{|p|p.is_a?(Hash) ? p["satellite_id"] : nil}
    q<<"duplicate_or_missing_proposal_satellite" if sats.any?{|v|!v.is_a?(String)||v.empty?}||sats.uniq.length!=sats.length
    h<<"insufficient_parallel_q_branches" if ps.length<2
    evidence={}
    ps.each do |p|
      next unless p.is_a?(Hash)
      q<<"invalid_hypothesis:#{p['proposal_id']}" unless p["hypothesis"].is_a?(String)&&!p["hypothesis"].strip.empty?
      cs=p["claims"]
      unless cs.is_a?(Array)&&!cs.empty? then h<<"missing_claims:#{p['proposal_id']}"; next end
      cs.each do |c|
        unless c.is_a?(Hash)&&c["claim_id"].is_a?(String)&&c["statement"].is_a?(String) then q<<"malformed_claim:#{p['proposal_id']}";next end
        v=c["confidence"];q<<"invalid_claim_confidence:#{c['claim_id']}" unless v.is_a?(Numeric)&&v.finite?&&v>=0&&v<=1
        h<<"claim_without_evidence:#{c['claim_id']}" unless c["evidence_ids"].is_a?(Array)&&!c["evidence_ids"].empty?
      end
      es=p["evidence"]
      unless es.is_a?(Array) then h<<"missing_evidence_array:#{p['proposal_id']}";next end
      es.each do |e|
        unless e.is_a?(Hash)&&e["evidence_id"].is_a?(String)&&!e["evidence_id"].empty? then q<<"malformed_evidence:#{p['proposal_id']}";next end
        id=e["evidence_id"];q<<"duplicate_evidence_id:#{id}" if evidence.key?(id);evidence[id]=e
        q<<"invalid_evidence_digest:#{id}" unless e["provenance_digest"].is_a?(String)&&DIGEST.match?(e["provenance_digest"])
        q<<"invalid_evidence_relation:#{id}" unless RELATIONS.include?(e["relation"])
        h<<"missing_evidence_source_or_timestamp:#{id}" unless e["source"].is_a?(String)&&!e["source"].empty?&&e["observed_at"].is_a?(String)&&!e["observed_at"].empty?
        cls=e["classification"]
        if !CLASSES.include?(cls) then h<<"unknown_evidence_classification:#{id}"
        elsif CLASSES.index(cls)>CLASSES.index(ceiling||"public") then q<<"classification_escalation:#{id}" end
        age=e["age_seconds"];ttl=e["ttl_seconds"]
        if !age.is_a?(Numeric)||!ttl.is_a?(Numeric) then h<<"unknown_evidence_freshness:#{id}"
        elsif age<0||ttl<=0 then q<<"invalid_evidence_freshness:#{id}"
        elsif age>ttl then h<<"stale_evidence:#{id}" end
      end
    end
    ps.each do |p|
      next unless p.is_a?(Hash)&&p["claims"].is_a?(Array)
      p["claims"].each{|c|Array(c.is_a?(Hash) ? c["evidence_ids"] : []).each{|id|h<<"unknown_evidence_reference:#{id}" unless evidence.key?(id)}}
    end
    rids=rs.map{|r|r.is_a?(Hash) ? r["review_id"] : nil}
    q<<"duplicate_or_missing_review_id" if rids.any?{|v|!v.is_a?(String)||v.empty?}||rids.uniq.length!=rids.length
    reviewers=rs.map{|r|r.is_a?(Hash) ? r["reviewer_satellite_id"] : nil}
    groups=rs.map{|r|r.is_a?(Hash) ? r["independence_group"] : nil}
    q<<"missing_reviewer_identity_or_independence_group" if reviewers.any?{|v|!v.is_a?(String)||v.empty?}||groups.any?{|v|!v.is_a?(String)||v.empty?}
    h<<"insufficient_independent_reviewers" if reviewers.compact.uniq.length<2||groups.compact.uniq.length<2
    byid=ps.select{|p|p.is_a?(Hash)}.to_h{|p|[p["proposal_id"],p]}
    rs.each do |r|
      next unless r.is_a?(Hash)
      p=byid[r["proposal_id"]];q<<"review_references_unknown_proposal" unless p
      q<<"author_cannot_independently_review:#{r['review_id']}" if p&&r["reviewer_satellite_id"]==p["satellite_id"]
      q<<"invalid_review_verdict:#{r['review_id']}" unless VERDICTS.include?(r["verdict"])
      v=r["confidence"];q<<"invalid_review_confidence:#{r['review_id']}" unless v.is_a?(Numeric)&&v.finite?&&v>=0&&v<=1
      h<<"review_missing_evidence_references:#{r['review_id']}" unless r["evidence_ids"].is_a?(Array)&&!r["evidence_ids"].empty?
      Array(r["evidence_ids"]).each{|id|h<<"review_unknown_evidence:#{id}" unless evidence.key?(id)}
    end
    h<<"proposal_without_review" if ps.any?{|p|p.is_a?(Hash)&&rs.none?{|r|r.is_a?(Hash)&&r["proposal_id"]==p["proposal_id"]}}
    conflicts=x["conflicts"]
    if !conflicts.is_a?(Array) then h<<"conflict_set_unknown"
    elsif conflicts.any?{|c|!c.is_a?(Hash)||c["resolved"]!=true} then h<<"unresolved_conflicts_present" end
    stats={"proposal_count"=>ps.length,"distinct_satellite_count"=>sats.compact.uniq.length,"evidence_count"=>evidence.length,
      "review_count"=>rs.length,"distinct_reviewer_count"=>reviewers.compact.uniq.length,
      "independence_group_count"=>groups.compact.uniq.length,
      "unresolved_conflict_count"=>conflicts.is_a?(Array) ? conflicts.count{|c|!c.is_a?(Hash)||c["resolved"]!=true} : nil}
    d=q.any? ? "quarantine" : (h.any? ? "hold" : "decision_proposal_ready_for_human_review")
    report(d,h,q,stats)
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACATFederatedCognitiveMesh.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end
