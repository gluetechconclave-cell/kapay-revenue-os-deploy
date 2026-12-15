# frozen_string_literal: true
require_relative "../scripts/acat-provider-neutral-execution-contract"
P=ACATProviderNeutralExecutionContract
def check(n,v); raise "FAIL #{n}" unless v; puts "PASS #{n}"; end
def req
 {"schema"=>"acat.execution-adapter-contract-request","version"=>1,
  "adapter"=>{"provider"=>"venue-placeholder","product"=>"spot","environment"=>"testnet",
   "capabilities"=>{"submit"=>true,"query"=>true,"cancel"=>true,"transfer"=>false,"withdrawal"=>false,"live"=>false}},
  "events"=>[{"event_id"=>"e1","sequence"=>1,"type"=>"submitted"},{"event_id"=>"e2","sequence"=>2,"type"=>"accepted"}]}
end
x=req
check("valid lifecycle",P.evaluate(x)["decision"]=="contract_trace_valid")
check("deterministic digest",P.evaluate(x)["report_digest"]==P.evaluate(x)["report_digest"])
x=req;x["adapter"]["environment"]="production"
check("production blocked",P.evaluate(x)["decision"]=="hold")
x=req;x["adapter"]["capabilities"]["transfer"]=true
check("transfer capability blocked",P.evaluate(x)["decision"]=="hold")
x=req;x["events"] << {"event_id"=>"e3","sequence"=>3,"type"=>"timeout"}
x["events"] << {"event_id"=>"e4","sequence"=>4,"type"=>"retry_authorized","same_client_order_id"=>true}
check("retry requires query first",P.evaluate(x)["decision"]=="quarantine")
x=req;x["events"] += [{"event_id"=>"e3","sequence"=>3,"type"=>"timeout"},{"event_id"=>"e4","sequence"=>4,"type"=>"query_reconciled","result"=>"not_found"},{"event_id"=>"e5","sequence"=>5,"type"=>"retry_authorized","same_client_order_id"=>true}]
check("retry after not-found reconciliation",P.evaluate(x)["decision"]=="contract_trace_valid")
x=req;x["events"] += [{"event_id"=>"e3","sequence"=>3,"type"=>"timeout"},{"event_id"=>"e4","sequence"=>4,"type"=>"query_reconciled","result"=>"open"},{"event_id"=>"e5","sequence"=>5,"type"=>"retry_authorized","same_client_order_id"=>true}]
check("no retry when order is open",P.evaluate(x)["decision"]=="quarantine")
x=req;x["events"] += [{"event_id"=>"e3","sequence"=>3,"type"=>"partial_fill","cumulative_filled_micros"=>40,"cumulative_fee_micros"=>2,"order_qty_micros"=>100},{"event_id"=>"e4","sequence"=>4,"type"=>"fill","cumulative_filled_micros"=>100,"cumulative_fee_micros"=>4,"order_qty_micros"=>100}]
check("partial and full fill monotonic",P.evaluate(x)["decision"]=="contract_trace_valid")
x=req;x["events"] << {"event_id"=>"e3","sequence"=>3,"type"=>"partial_fill","cumulative_filled_micros"=>101,"cumulative_fee_micros"=>2,"order_qty_micros"=>100}
check("overfill rejected",P.evaluate(x)["decision"]=="quarantine")
x=req; duplicate={"event_id"=>"e3","sequence"=>3,"type"=>"accepted"}; x["events"] << duplicate; x["events"] << duplicate.dup
check("identical event replay is idempotent",P.evaluate(x)["decision"]=="contract_trace_valid")
x=req;x["events"] << {"event_id"=>"e3","sequence"=>3,"type"=>"accepted"}
x["events"] << {"event_id"=>"e3","sequence"=>4,"type"=>"rejected"}
check("duplicate id collision rejected",P.evaluate(x)["decision"]=="quarantine")
x=req;x["events"] << {"event_id"=>"e3","sequence"=>3,"type"=>"accepted"}
x["events"] << {"event_id"=>"e4","sequence"=>2,"type"=>"accepted"}
check("non-monotonic sequence rejected",P.evaluate(x)["decision"]=="quarantine")
x=req;x["events"] << {"event_id"=>"e3","sequence"=>3,"type"=>"accepted"}
x["events"] << {"event_id"=>"e4","sequence"=>4,"type"=>"partial_fill","cumulative_filled_micros"=>10,"cumulative_fee_micros"=>1,"order_qty_micros"=>10}
x["events"] << {"event_id"=>"e5","sequence"=>5,"type"=>"accepted"}
check("event after terminal rejected",P.evaluate(x)["decision"]=="quarantine")
puts "12 tests, 12 assertions"
