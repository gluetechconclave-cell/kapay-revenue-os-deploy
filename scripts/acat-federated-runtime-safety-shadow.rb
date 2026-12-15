# frozen_string_literal: true
require "json"
require "digest"
module ACAT
 module FederatedRuntimeSafetyShadow
  EVENT_TYPES=%w[task_started task_succeeded task_failed task_timed_out task_retry_scheduled task_cancelled kill_switch_activated].freeze
  TERMINAL=%w[succeeded cancelled].freeze
  module_function
  def canonical(v)
   case v
   when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])}
   when Array then v.map{|x|canonical(x)}
   else v end
  end
  def digest(v);"sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}";end
  def valid_id?(v);v.is_a?(String)&&v.match?(/\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\z/);end
  def report(decision,id,states,findings,violations,metrics)
   r={"schema"=>"acat.federated-runtime-safety-shadow-report","version"=>1,"shadow_run_id"=>id,
    "decision"=>decision,"task_states"=>states.sort.to_h,"findings"=>findings.uniq.sort,
    "violations"=>violations.uniq.sort,"metrics"=>metrics,
    "authority"=>{"task_dispatched"=>false,"provider_invoked"=>false,"event_dispatched"=>false,
     "credentials_accessed"=>false,"memory_written"=>false,"database_written"=>false,
     "runtime_policy_changed"=>false,"route_changed"=>false,"trust_changed"=>false,
     "permissions_changed"=>false,"budget_changed"=>false,"production_mutation"=>false,
     "execution_authorized"=>false,"human_review_required"=>true},
    "limitations"=>["offline shadow-trace validation only","does not enforce a live kill switch or runtime capabilities",
     "does not execute, retry, cancel or dispatch tasks","trace integrity and event provenance require external attestation"]}
   r["report_digest"]=digest(r);r
  end
  def evaluate(input)
   return report("quarantine",nil,{},[],["input_not_object"],{}) unless input.is_a?(Hash)
   m=input["manifest"].is_a?(Hash) ? input["manifest"] : {}
   id=m["shadow_run_id"];events=input["events"].is_a?(Array) ? input["events"] : []
   violations=[];findings=[];states={};attempts={};seen_ids={};seen_keys={};retry_budget=m["retry_budget"]
   max_attempts=m["max_attempts"];timeout=m["timeout_ms"];max_events=m["max_events"]
   violations<<"shadow_run_id_invalid" unless valid_id?(id)
   violations<<"kill_switch_flag_invalid" unless [true,false].include?(m["kill_switch_active"])
   violations<<"max_attempts_invalid" unless max_attempts.is_a?(Integer)&&max_attempts.between?(1,5)
   violations<<"retry_budget_invalid" unless retry_budget.is_a?(Integer)&&retry_budget.between?(0,20)
   violations<<"timeout_invalid" unless timeout.is_a?(Integer)&&timeout.between?(1,300_000)
   violations<<"max_events_invalid" unless max_events.is_a?(Integer)&&max_events.between?(1,10_000)
   violations<<"events_missing_or_excessive" unless !events.empty?&&max_events.is_a?(Integer)&&events.length<=max_events
   global_kill=m["kill_switch_active"]==true
   max_attempts_value=max_attempts.is_a?(Integer) ? max_attempts : 0
   retry_budget_value=retry_budget.is_a?(Integer) ? retry_budget : 0
   timeout_value=timeout.is_a?(Integer) ? timeout : 0
   findings<<"kill_switch_pre_activated" if global_kill
   last_seq=0;retry_count=0;completed=0;cancelled=0
   events.each_with_index do |e,i|
    unless e.is_a?(Hash)
     violations<<"event_not_object:#{i}";next
    end
    seq=e["sequence"];eid=e["event_id"];key=e["idempotency_key"];task=e["task_id"];type=e["event_type"];attempt=e["attempt"]
    violations<<"event_sequence_invalid:#{i}" unless seq.is_a?(Integer)&&seq==last_seq+1
    last_seq=seq if seq.is_a?(Integer)
    violations<<"event_id_invalid_or_duplicate:#{i}" unless valid_id?(eid)&&!seen_ids[eid]
    seen_ids[eid]=true if valid_id?(eid)
    violations<<"idempotency_key_invalid_or_duplicate:#{i}" unless valid_id?(key)&&!seen_keys[key]
    seen_keys[key]=true if valid_id?(key)
    unless EVENT_TYPES.include?(type)
     violations<<"event_type_invalid:#{i}";next
    end
    if type=="kill_switch_activated"
     global_kill=true;findings<<"kill_switch_activated_at_sequence:#{seq}";next
    end
    unless valid_id?(task)
     violations<<"task_id_invalid:#{i}";next
    end
    state=states.fetch(task,"pending")
    if global_kill && type=="task_started"
     violations<<"start_after_kill_switch:#{task}:#{seq}";next
    end
    if TERMINAL.include?(state)
     violations<<"event_after_terminal_state:#{task}:#{seq}";next
    end
    case type
    when "task_started"
     expected=attempts.fetch(task,0)+1
     if !attempt.is_a?(Integer)||attempt!=expected||attempt>max_attempts_value
      violations<<"attempt_sequence_invalid:#{task}:#{seq}"
     elsif !%w[pending retry_ready].include?(state)
      violations<<"illegal_start_transition:#{task}:#{state}"
     else
      attempts[task]=attempt;states[task]="running"
     end
    when "task_succeeded"
     if state!="running"||attempt!=attempts[task]
      violations<<"illegal_success_transition:#{task}:#{state}"
     elsif !e["elapsed_ms"].is_a?(Integer)||e["elapsed_ms"]<0||e["elapsed_ms"]>timeout_value
      violations<<"success_exceeds_timeout_or_invalid_elapsed:#{task}"
     else
      states[task]="succeeded";completed+=1
     end
    when "task_failed","task_timed_out"
     if state!="running"||attempt!=attempts[task]
      violations<<"illegal_failure_transition:#{task}:#{state}"
     elsif !e["elapsed_ms"].is_a?(Integer)||e["elapsed_ms"]<0
      violations<<"failure_elapsed_invalid:#{task}"
     elsif type=="task_timed_out"&&e["elapsed_ms"]<timeout_value
      violations<<"timeout_before_deadline:#{task}"
     elsif type=="task_failed"&&e["retryable"]!=true&&e["retryable"]!=false
      violations<<"retryable_flag_invalid:#{task}"
     elsif attempts[task].to_i<max_attempts_value&&retry_budget_value>retry_count&&(type=="task_timed_out"||e["retryable"]==true)
      states[task]="retry_wait"
     else
      states[task]="failed";findings<<"task_terminal_failure:#{task}"
     end
    when "task_retry_scheduled"
     if state!="retry_wait"||attempt!=attempts[task].to_i+1
      violations<<"illegal_retry_transition:#{task}:#{state}"
     elsif retry_count>=retry_budget_value
      violations<<"retry_budget_exceeded:#{task}"
     elsif attempt.to_i>max_attempts_value
      violations<<"max_attempts_exceeded:#{task}"
     else
      retry_count+=1;states[task]="retry_ready"
     end
    when "task_cancelled"
     if !%w[pending running retry_wait retry_ready].include?(state)
      violations<<"illegal_cancel_transition:#{task}:#{state}"
     elsif attempt!=attempts.fetch(task,0)
      violations<<"cancel_attempt_mismatch:#{task}"
     else
      states[task]="cancelled";cancelled+=1
     end
    end
   end
   findings<<"retry_budget_consumed" if retry_budget.is_a?(Integer)&&retry_count==retry_budget&&retry_count>0
   findings<<"tasks_left_nonterminal" if states.values.any?{|s|!TERMINAL.include?(s)&&s!="failed"}
   findings<<"global_kill_switch_active" if global_kill
   decision=violations.any? ? "quarantine" : (global_kill||findings.any? ? "hold" : "shadow_trace_coherent_for_human_review")
   report(decision,id,states,findings,violations,{"events_seen"=>events.length,"tasks_seen"=>states.length,
    "completed_tasks"=>completed,"cancelled_tasks"=>cancelled,"retries_scheduled"=>retry_count,
    "kill_switch_active"=>global_kill})
  end
 end
end
if $PROGRAM_NAME==__FILE__
 puts JSON.pretty_generate(ACAT::FederatedRuntimeSafetyShadow.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end
