-- Disposable PostgreSQL contract for deterministic commission arithmetic.
-- Does not access application or Supabase Production schema.
begin;
create schema commission_g7_contract;
create function commission_g7_contract.calc(
 p_type text,p_value numeric,p_basis numeric,p_currency text,
 p_terms_currency text,p_precision int,p_min_basis numeric,p_max_commission numeric
) returns numeric language plpgsql immutable as $$
declare v_amount numeric;
begin
 if p_type is null or p_type not in ('fixed','percentage')
    or p_value is null or p_value<0
    or p_currency is null or p_currency !~ '^[A-Z]{3}
   raise exception 'commission_terms_invalid';
 end if;
 if p_type='percentage' and p_basis is null then
   raise exception 'commission_basis_required';
 end if;
 if p_basis is not null and p_basis<0 then
   raise exception 'commission_basis_negative';
 end if;
 if p_min_basis is not null and (p_basis is null or p_basis<p_min_basis) then
   raise exception 'commission_basis_below_minimum';
 end if;
 if p_type='percentage' then v_amount:=round(p_basis*p_value/100,p_precision);
 else v_amount:=round(p_value,p_precision);
 end if;
 if p_max_commission is not null then v_amount:=least(v_amount,p_max_commission); end if;
 return round(v_amount,p_precision);
end $$;

do $$
begin
 if commission_g7_contract.calc('percentage',12.5,100,'USD','USD',2,null,null)<>12.50 then
   raise exception 'percentage_formula_failed';
 end if;
 if commission_g7_contract.calc('fixed',1.005,null,'USD','USD',2,null,null)<>1.01 then
   raise exception 'half_up_tie_rounding_failed';
 end if;
 if commission_g7_contract.calc('fixed',7.777,null,'USD','USD',2,null,null)<>7.78 then
   raise exception 'fixed_rounding_failed';
 end if;
 if commission_g7_contract.calc('percentage',50,100,'USD','USD',2,null,20)<>20.00 then
   raise exception 'maximum_cap_failed';
 end if;
 begin
   perform commission_g7_contract.calc('percentage',10,100,'EUR','USD',2,null,null);
   raise exception 'currency_mismatch_not_rejected';
 exception when others then
   if sqlerrm='currency_mismatch_not_rejected' then raise; end if;
 end;
end $$;
rollback;

    or p_terms_currency is null or p_currency<>p_terms_currency
    or p_precision is null or p_precision not between 0 and 4
    or (p_min_basis is not null and p_min_basis<0)
    or (p_max_commission is not null and p_max_commission<0) then
   raise exception 'commission_terms_invalid';
 end if;
 if p_type='percentage' and p_basis is null then
   raise exception 'commission_basis_required';
 end if;
 if p_basis is not null and p_basis<0 then
   raise exception 'commission_basis_negative';
 end if;
 if p_min_basis is not null and (p_basis is null or p_basis<p_min_basis) then
   raise exception 'commission_basis_below_minimum';
 end if;
 if p_type='percentage' then v_amount:=round(p_basis*p_value/100,p_precision);
 else v_amount:=round(p_value,p_precision);
 end if;
 if p_max_commission is not null then v_amount:=least(v_amount,p_max_commission); end if;
 return round(v_amount,p_precision);
end $$;

do $$
begin
 if commission_g7_contract.calc('percentage',12.5,100,'USD','USD',2,null,null)<>12.50 then
   raise exception 'percentage_formula_failed';
 end if;
 if commission_g7_contract.calc('fixed',7.777,null,'USD','USD',2,null,null)<>7.78 then
   raise exception 'fixed_rounding_failed';
 end if;
 if commission_g7_contract.calc('percentage',50,100,'USD','USD',2,null,20)<>20.00 then
   raise exception 'maximum_cap_failed';
 end if;
 begin
   perform commission_g7_contract.calc('percentage',10,100,'EUR','USD',2,null,null);
   raise exception 'currency_mismatch_not_rejected';
 exception when others then
   if sqlerrm='currency_mismatch_not_rejected' then raise; end if;
 end;
end $$;
rollback;
