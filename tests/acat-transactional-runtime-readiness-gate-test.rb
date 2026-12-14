# frozen_string_literal: true
require "json";require_relative "../scripts/acat-transactional-runtime-readiness-gate";E=ACAT::RuntimeReadinessGate
def fixture
 v=%w[20261206063838 20261206063848 20261206063906 20261206063918 20261206134645 20261206135321 20261206140202 20261206140300 20261206141050 20261206141106 20261206150920 20261206152526 20261206160503 20261206162400 20261206163622 20261206164200 20261206165714 20261206170700 20261206170926 20261206171051]
 {"repository_migration_versions"=>v.dup,"database_migration_versions"=>v.dup,"private_rls_findings"=>[],"migration_ledger_verified"=>true,"stage_3a31_evidence"=>"passed","known_non_atomic_write_paths"=>0,"runtime_schema_reviewed"=>true,"rls_matrix_reviewed"=>true,"isolated_shadow_approval"=>true,"independent_kill_switch_verified"=>true,"budget_ceiling_defined"=>true,"retention_policy_defined"=>true}
end
def check(n,v);raise "FAIL #{n}" unless v;puts "PASS #{n}";end
r=E.evaluate(fixture);check("all gates pass to design review",r["decision"]=="eligible_for_isolated_shadow_design_review")
check("never activates shadow runtime",r.dig("authority","isolated_shadow_activation")==false)
check("never applies DDL",r.dig("execution_boundary","database_ddl")==false)
x=fixture;x["database_migration_versions"]<< "99999999999999";z=E.evaluate(x);check("missing source migration holds",z["decision"]=="hold"&&z.dig("migration_reconciliation","missing_repository_versions").include?("99999999999999"))
x=fixture;x["repository_migration_versions"]<< "99999999999998";check("unapplied repo migration warns",E.evaluate(x)["warnings"].include?("repository_migrations_not_applied"))
x=fixture;x["private_rls_findings"]=[{"schema"=>"private","table"=>"user_roles","rls_enabled"=>true,"policy_names"=>[]}];check("private RLS gap holds",E.evaluate(x)["reasons"].any?{|v|v.include?("private_rls_without_policy")})
x=fixture;x["migration_ledger_verified"]=false;check("unverified ledger holds",E.evaluate(x)["decision"]=="hold")
x=fixture;x["stage_3a31_evidence"]="pending";check("pending prior stage holds",E.evaluate(x)["decision"]=="hold")
x=fixture;x["known_non_atomic_write_paths"]=1;check("non atomic path holds",E.evaluate(x)["decision"]=="hold")
%w[runtime_schema_reviewed rls_matrix_reviewed isolated_shadow_approval independent_kill_switch_verified budget_ceiling_defined retention_policy_defined].each{|k|x=fixture;x[k]=false;check("#{k} required",E.evaluate(x)["decision"]=="hold")}
x=fixture;x["repository_migration_versions"]<<x["repository_migration_versions"][0];check("duplicate migration ID holds",E.evaluate(x)["decision"]=="hold")
check("report digest deterministic",E.evaluate(fixture)["report_digest"]==E.evaluate(fixture)["report_digest"])
puts "15 tests, 15 assertions"
