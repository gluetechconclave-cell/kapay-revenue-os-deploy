# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-q-branch-evolution-lab"
M="sha256:#{'a'*64}"; P="sha256:#{'b'*64}"; E="sha256:#{'c'*64}"
def branch(id,score,extra={})
  {"branch_id"=>id,"experiment_id"=>"exp-#{id}","artifact_digest"=>"sha256:#{id=='a' ? '1'*64 : '2'*64}","environment_digest"=>E,"rollback_ref"=>"rollback/#{id}","benchmark_digest"=>M,"policy_version"=>"policy-v1","budget"=>{"limit"=>10,"actual"=>4},"regression_count"=>0,"metrics"=>{"quality"=>score,"latency_ms"=>100}}.merge(extra)
end
def input(rows)
  {"manifest"=>{"benchmark_digest"=>M,"policy_version"=>"policy-v1","metric_suite_digest"=>P,"metric_directions"=>{"quality"=>"maximize","latency_ms"=>"minimize"},"minimum_branches"=>2},"branches"=>rows}
end
def check(n,v); abort("FAIL: #{n}") unless v; puts("PASS: #{n}"); end
good=ACAT::QBranchEvolutionLab.evaluate(input([branch("a",0.9),branch("b",0.8)]))
check("valid candidates eligible",good["decision"]=="eligible_for_comparative_review")
check("Pareto frontier",good["pareto_frontier_branch_ids"]==["a"])
check("no automatic authority",good["authority"].values_at("automatic_winner_selection","automatic_artifact_transfer","execution_authority_transfer")==[false,false,false])
check("deterministic digest",good["report_digest"]==ACAT::QBranchEvolutionLab.evaluate(input([branch("a",0.9),branch("b",0.8)]))["report_digest"])
check("policy mismatch quarantined",ACAT::QBranchEvolutionLab.evaluate(input([branch("a",0.9),branch("b",0.8,"policy_version"=>"other")]))["decision"]=="quarantine")
over=ACAT::QBranchEvolutionLab.evaluate(input([branch("a",0.9),branch("b",0.8,"budget"=>{"limit"=>1,"actual"=>2})]))
check("budget overrun quarantined",over["quarantine_reasons"].any?{|r|r.start_with?("budget_overrun")})
check("missing metric holds",ACAT::QBranchEvolutionLab.evaluate(input([branch("a",0.9),branch("b",0.8,"metrics"=>{"quality"=>0.8})]))["decision"]=="hold")
check("duplicate identity quarantined",ACAT::QBranchEvolutionLab.evaluate(input([branch("a",0.9),branch("a",0.8)]))["decision"]=="quarantine")
check("missing regression evidence holds",ACAT::QBranchEvolutionLab.evaluate(input([branch("a",0.9,"regression_count"=>nil),branch("b",0.8)]))["decision"]=="hold")
check("undersized set holds",ACAT::QBranchEvolutionLab.evaluate(input([branch("a",0.9)]))["decision"]=="hold")
puts "All Q-Branch Evolution Lab checks passed."
