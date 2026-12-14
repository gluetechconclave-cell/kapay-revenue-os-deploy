# frozen_string_literal: true
require "json"
require "digest"
require "tmpdir"
require_relative "../scripts/acat-authorization-provenance"

E = ACAT::AuthorizationProvenance
def check(name, value)
  raise "FAIL #{name}" unless value
  puts "PASS #{name}"
end
def fixture
  {
    "private_schema"=>{"usage"=>{"anon"=>false,"authenticated"=>true,"service_role"=>false,"postgres"=>true}},
    "tables"=>%w[user_roles direction_memberships].map{|n|{"name"=>"private.#{n}","rls_enabled"=>true,"policies"=>[],"grants"=>{"anon"=>[],"authenticated"=>[],"service_role"=>[],"postgres"=>["SELECT"]}}},
    "helpers"=>%w[is_admin can_edit_any_direction can_edit_direction has_direction_access].map{|n|{"name"=>"private.#{n}","security"=>"DEFINER","owner"=>"postgres","search_path"=>"","execute_roles"=>["authenticated","postgres"],"actor_binding"=>"auth.uid()","accepts_arbitrary_user_id"=>false}},
    "advisor_findings"=>[]
  }
end

s=fixture
r=E.evaluate(s)
check("expected access model passes",r["decision"]=="reviewed_safe_deny_with_helper_api")
check("deterministic digest",r["report_digest"]==E.evaluate(s)["report_digest"])
check("no policy mutation authority",r.dig("authority","authorization_policy_change_authorized")==false)
check("no database writes",r.dig("execution_boundary","database_writes")==false)

s=fixture;s["tables"][0]["grants"]["authenticated"]=["SELECT"]
check("direct authenticated grant holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["tables"][1]["rls_enabled"]=false
check("RLS disabled holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["private_schema"]["usage"]["anon"]=true
check("anon schema usage holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["helpers"][0]["search_path"]="public"
check("unsafe search path holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["helpers"][1]["execute_roles"]=["anon","authenticated"]
check("anon helper execution holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["helpers"][2]["accepts_arbitrary_user_id"]=true
check("arbitrary user selector holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["tables"][0]["policies"]=[{"name"=>"broad_policy"}]
check("unexpected direct policy requires review",E.evaluate(s)["decision"]=="hold")
s=fixture;s["helpers"].pop
check("missing helper holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["private_schema"]["usage"]["service_role"]=true
check("unreviewed service role schema access holds",E.evaluate(s)["decision"]=="hold")
puts "10 tests, 10 assertions"
