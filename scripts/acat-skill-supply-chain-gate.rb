# frozen_string_literal: true
require "json"
require "digest"
module ACAT
  module SkillSupplyChainGate
    module_function
    D=/\\Asha256:[0-9a-f]{64}\\z/; I=/\\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\\z/
    ALLOWED=%w[procedure prompt_template evaluation_rubric code_module adapter_spec workflow_template documentation].freeze
    REQUIRED=%w[static_analysis dependency_audit malware_scan secret_scan].freeze
    DENY=%w[credentials secrets api_keys tokens passwords private_keys model_weights model_identity agent_identity trust_roots permissions capabilities execution_authority budget_ceiling oauth_scopes system_policy].freeze
    def canon(v);v.is_a?(Hash) ? v.keys.sort.each_with_object({}){|k,o|o[k]=canon(v[k])} : (v.is_a?(Array) ? v.map{|x|canon(x)} : v);end
    def digest(v);"sha256:#{Digest::SHA256.hexdigest(JSON.generate(canon(v)))}";end
    def vd(v);v.is_a?(String)&&v.match?(D);end
    def vi(v);v.is_a?(String)&&v.match?(I);end
    def forbidden(v,path="package",out=[]);case v;when Hash;v.each{|k,x|out<<"#{path}.#{k}" if DENY.include?(k.to_s.downcase.gsub(/[^a-z0-9_]/,""));forbidden(x,"#{path}.#{k}",out)};when Array;v.each_with_index{|x,i|forbidden(x,"#{path}[#{i}]",out)};end;out;end
    def report(dec,id,h,q,c)
      r={"schema"=>"acat.skill-supply-chain-report","version"=>1,"package_id"=>id,"decision"=>dec,"checks"=>c,"holds"=>h.uniq.sort,"quarantine_reasons"=>q.uniq.sort,
      "sandbox_contract"=>{"artifact_execution_performed"=>false,"network_access"=>false,"credential_access"=>false,"filesystem_write_access"=>false,"provider_invocation"=>false,"read_only_execution_plan_only"=>true},
      "promotion_contract"=>{"eligible_for_human_review_only"=>dec=="skill_package_eligible_for_human_review","promotion_executed"=>false,"target_modified"=>false,"rollback_executed"=>false,"human_approval_required"=>true},
      "authority"=>{"skill_promoted"=>false,"memory_written"=>false,"database_written"=>false,"provider_invoked"=>false,"runtime_route_changed"=>false,"trust_changed"=>false,"permissions_changed"=>false,"budget_changed"=>false,"production_mutation"=>false,"execution_authorized"=>false},
      "limitations"=>["Offline metadata/evidence gate only; no artifact is executed or isolated.","Scanner results, SBOM claims and signature references are supplied evidence and are not independently authenticated.","Digests do not prove safety, provenance or publisher identity.","Real isolation, cryptographic verification and malware analysis require separately operated controls."]}
      r["report_digest"]=digest(r);r
    end
    def evaluate(x)
      h=[];q=[];c={};x=x.is_a?(Hash) ? x : {};m=x["manifest"].is_a?(Hash) ? x["manifest"] : {};a=x["artifact"].is_a?(Hash) ? x["artifact"] : {};p=x["provenance"].is_a?(Hash) ? x["provenance"] : {};s=x["sbom"].is_a?(Hash) ? x["sbom"] : {};sc=x["scans"].is_a?(Array) ? x["scans"] : [];b=x["sandbox_plan"].is_a?(Hash) ? x["sandbox_plan"] : {};r=x["rollback"].is_a?(Hash) ? x["rollback"] : {};id=m["package_id"]
      q<<"package_identity_invalid" unless vi(id);q.concat(forbidden(x))
      h<<"artifact_type_not_allowlisted" unless ALLOWED.include?(a["artifact_type"]);fs=a["files"].is_a?(Array) ? a["files"] : [];h<<"artifact_inventory_missing" if fs.empty?;paths=fs.map{|f|f.is_a?(Hash) ? f["path"] : nil}
      q<<"artifact_path_invalid_or_duplicate" if paths.any?{|v|!v.is_a?(String)||v.empty?||v.start_with?("/")||v.split("/").include?("..")}||paths.uniq.length!=paths.length
      fs.each{|f|next unless f.is_a?(Hash);h<<"file_digest_invalid" unless vd(f["digest"]);h<<"file_size_invalid" unless f["size_bytes"].is_a?(Integer)&&f["size_bytes"]>=0}
      h<<"artifact_digest_invalid" unless vd(a["artifact_digest"]);c["artifact_inventory_valid"]=h.none?{|v|v.start_with?("artifact_")||v.start_with?("file_")}
      q<<"provenance_subject_mismatch" unless p["subject_digest"]==a["artifact_digest"];h<<"provenance_source_missing" unless vi(p["source_id"]);h<<"provenance_builder_missing" unless vi(p["builder_id"]);h<<"provenance_timestamp_invalid" unless p["created_at"].is_a?(String)&&p["created_at"].match?(/\\A\\d{4}-\\d{2}-\\d{2}T/);h<<"signature_reference_missing" unless vd(p["signature_digest"]);h<<"trust_root_pin_missing" unless vd(p["trust_root_digest"]);c["provenance_bound"]=h.none?{|v|v.start_with?("provenance_")||v.start_with?("signature_")||v.start_with?("trust_root_")}&&q.none?{|v|v.start_with?("provenance_")}
      deps=s["dependencies"].is_a?(Array) ? s["dependencies"] : [];h<<"sbom_format_invalid" unless %w[SPDX-2.3 CycloneDX-1.6].include?(s["format"]);h<<"sbom_inventory_missing" if deps.empty?;deps.each{|d|h<<"sbom_dependency_incomplete" unless d.is_a?(Hash)&&%w[name version license].all?{|k|vi(d[k])}};h<<"sbom_digest_invalid" unless vd(s["digest"]);c["sbom_declared"]=h.none?{|v|v.start_with?("sbom_")}
      names=sc.map{|v|v.is_a?(Hash) ? v["name"] : nil};missing=REQUIRED-names;h<<"required_scan_missing" unless missing.empty?;q<<"duplicate_scan_record" if names.compact.uniq.length!=names.compact.length
      sc.each{|v|next unless v.is_a?(Hash);h<<"scan_tool_missing" unless vi(v["tool_id"]);h<<"scan_evidence_digest_invalid" unless vd(v["evidence_digest"]);q<<"malware_finding" if v["name"]=="malware_scan"&&v["status"]=="malicious";h<<"scan_not_clean" unless v["status"]=="clean";h<<"scan_stale" unless v["fresh"]==true};c["required_scans_present"]=missing.empty?
      caps=b["allowed_capabilities"].is_a?(Array) ? b["allowed_capabilities"] : [];deny=%w[network credentials secrets filesystem_write process_spawn provider_invoke database_write memory_write production_write];q<<"sandbox_forbidden_capability" unless (caps&deny).empty?;h<<"sandbox_not_read_only" unless b["read_only"]==true;lim=b["limits"].is_a?(Hash) ? b["limits"] : {};h<<"sandbox_limits_missing" unless %w[cpu_ms memory_mb wall_time_ms].all?{|k|lim[k].is_a?(Integer)&&lim[k]>0};h<<"sandbox_execution_mode_invalid" unless b["execution_mode"]=="not_executed_metadata_review_only";c["sandbox_plan_constrained"]=q.none?{|v|v.start_with?("sandbox_")}&&h.none?{|v|v.start_with?("sandbox_")}
      h<<"rollback_reference_missing" unless vd(r["previous_release_digest"]);h<<"rollback_validation_missing" unless r["validation_evidence"].is_a?(String)&&!r["validation_evidence"].empty?;h<<"rollback_owner_missing" unless vi(r["owner_id"]);c["rollback_plan_present"]=h.none?{|v|v.start_with?("rollback_")}
      report(q.any? ? "quarantine" : (h.any? ? "hold" : "skill_package_eligible_for_human_review"),id,h,q,c)
    rescue StandardError=>e;report("quarantine",nil,["evaluation_error:#{e.class.name}"],["malformed_input"],{});end
  end
end
if $PROGRAM_NAME==__FILE__;puts JSON.pretty_generate(ACAT::SkillSupplyChainGate.evaluate(JSON.parse(File.read(ARGV.fetch(0)))));end
