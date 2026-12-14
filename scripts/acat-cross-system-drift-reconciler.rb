#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "time"
module ACAT
  module CrossSystemDriftReconciler
    class ContractError < StandardError; end
    PROVIDERS=%w[github cloudflare supabase].freeze
    STATUSES=%w[observed unavailable error].freeze
    SAFE_FACTS=%w[head_sha conclusion artifact_digest source_sha migration_files applied_migration_ids schema_digest deployment_id build_id commit_sha].freeze
    module_function
    def reconcile(snapshot:,now:,max_age_seconds:3600)
      raise ContractError,"snapshot must be object" unless snapshot.is_a?(Hash)
      obs=snapshot["observations"]
      raise ContractError,"observations must be non-empty" unless obs.is_a?(Array) && !obs.empty?
      raise ContractError,"max_age_seconds must be positive" unless max_age_seconds.is_a?(Integer) && max_age_seconds.positive?
      instant=parse_time(now); index={}
      obs.each do |item|
        validate!(item); key=[item["provider"],item["resource"]]
        raise ContractError,"duplicate resource observation" if index.key?(key)
        observed=parse_time(item["observed_at"]); age=(instant-observed).to_i
        raise ContractError,"future observation rejected" if age.negative?
        index[key]=item.merge("_fresh"=>(age<=max_age_seconds))
      end
      findings=[]
      findings << compare("source_ci_head","Repository HEAD equals CI tested HEAD",value(index,["github","repository"],"head_sha"),value(index,["github","workflow_run"],"head_sha"),index,[["github","repository"],["github","workflow_run"]])
      findings << compare("artifact_source","Artifact source commit equals repository HEAD",value(index,["github","artifact"],"source_sha"),value(index,["github","repository"],"head_sha"),index,[["github","artifact"],["github","repository"]])
      findings << compare("deployment_artifact","Cloudflare artifact digest equals GitHub artifact digest",value(index,["cloudflare","deployment"],"artifact_digest"),value(index,["github","artifact"],"artifact_digest"),index,[["cloudflare","deployment"],["github","artifact"]])
      findings << compare("deployment_source","Cloudflare source commit equals artifact source commit",value(index,["cloudflare","deployment"],"source_sha"),value(index,["github","artifact"],"source_sha"),index,[["cloudflare","deployment"],["github","artifact"]])
      findings << migration_check(index)
      drift=findings.count{|f|f["state"]=="drift"}; unknown=findings.count{|f|f["state"]=="unknown"}
      state=drift.positive? ? "drift_detected" : (unknown.positive? ? "unknown" : "synchronized")
      {"contract"=>"acat.cross_system_drift_report","version"=>1,"generated_at"=>instant.iso8601,
       "overall_state"=>state,"finding_count"=>findings.length,"drift_count"=>drift,
       "unknown_count"=>unknown,"synchronized_count"=>findings.length-drift-unknown,
       "findings"=>findings,"execution"=>"not_executed","mutations"=>false}
    end
    def compare(id,description,left,right,index,keys)
      return finding(id,description,"unknown","required evidence missing or not observed",keys) if keys.any?{|k|!usable?(index[k])}
      return finding(id,description,"unknown","required evidence is stale",keys) if keys.any?{|k|!index[k]["_fresh"]}
      return finding(id,description,"unknown","comparison field missing",keys) if left.nil? || right.nil? || left.to_s.empty? || right.to_s.empty?
      state=left==right ? "synchronized" : "drift"
      finding(id,description,state,state=="drift" ? "compared values differ" : "compared values match",keys)
    end
    def migration_check(index)
      keys=[["github","repository"],["supabase","migrations"]]
      return finding("migration_source","Every applied migration exists in repository source","unknown","required evidence missing or not observed",keys) if keys.any?{|k|!usable?(index[k])}
      return finding("migration_source","Every applied migration exists in repository source","unknown","required evidence is stale",keys) if keys.any?{|k|!index[k]["_fresh"]}
      source=value(index,keys[0],"migration_files"); applied=value(index,keys[1],"applied_migration_ids")
      return finding("migration_source","Every applied migration exists in repository source","unknown","migration identifier list missing",keys) unless source.is_a?(Array) && applied.is_a?(Array)
      missing=applied.map(&:to_s)-source.map(&:to_s)
      finding("migration_source","Every applied migration exists in repository source",missing.empty? ? "synchronized" : "drift",
       missing.empty? ? "all applied migration identifiers exist in source" : "applied migrations absent from repository source",keys,
       {"untracked_applied_migrations"=>missing})
    end
    def finding(id,description,state,reason,keys,extra={})
      {"id"=>id,"description"=>description,"state"=>state,"reason"=>reason,
       "evidence_resources"=>keys.map{|p,r|"#{p}:#{r}"}}.merge(extra)
    end
    def usable?(item); item && item["status"]=="observed"; end
    def value(index,key,fact); item=index[key]; item && item.fetch("facts",{})[fact]; end
    def validate!(item)
      raise ContractError,"observation must be object" unless item.is_a?(Hash)
      raise ContractError,"provider not allowlisted" unless PROVIDERS.include?(item["provider"])
      raise ContractError,"resource required" unless item["resource"].is_a?(String) && !item["resource"].empty?
      raise ContractError,"request id required" unless item["source_request_id"].is_a?(String) && !item["source_request_id"].empty?
      raise ContractError,"timestamp required" unless item["observed_at"].is_a?(String)
      raise ContractError,"invalid status" unless STATUSES.include?(item["status"])
      facts=item.fetch("facts",{}); raise ContractError,"facts must be object" unless facts.is_a?(Hash)
      facts.each do |key,val|
        raise ContractError,"fact key not allowlisted" unless SAFE_FACTS.include?(key.to_s)
        valid=val.is_a?(String)||val.is_a?(Integer)||val.is_a?(Float)||val==true||val==false||val.nil?||
          (val.is_a?(Array)&&val.all?{|v|v.is_a?(String)||v.is_a?(Integer)})
        raise ContractError,"unsupported fact value" unless valid
      end
    end
    def parse_time(v); Time.iso8601(v.to_s).utc; rescue ArgumentError; raise ContractError,"timestamp must be ISO-8601"; end
    private_class_method :parse_time
  end
end
if $PROGRAM_NAME==__FILE__
  input=JSON.parse($stdin.read)
  puts JSON.pretty_generate(ACAT::CrossSystemDriftReconciler.reconcile(snapshot:input.fetch("snapshot"),now:input.fetch("now"),max_age_seconds:input.fetch("max_age_seconds",3600)))
end
