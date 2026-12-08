-- G27 finance ownership preflight. READ ONLY; do not remove transaction guard.
BEGIN READ ONLY;

-- Presence, row counts and current RLS posture for the finance source family.
SELECT c.relname AS table_name,
       c.relrowsecurity AS rls_enabled,
       c.relforcerowsecurity AS force_rls,
       CASE WHEN c.relname='affiliate_conversions' THEN (SELECT count(*) FROM public.affiliate_conversions)
            WHEN c.relname='affiliate_commissions' THEN (SELECT count(*) FROM public.affiliate_commissions)
            WHEN c.relname='affiliate_payouts' THEN (SELECT count(*) FROM public.affiliate_payouts)
            WHEN c.relname='affiliate_expenses' THEN (SELECT count(*) FROM public.affiliate_expenses)
       END AS row_count
FROM pg_class c
JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public'
  AND c.relname IN ('affiliate_conversions','affiliate_commissions','affiliate_payouts','affiliate_expenses')
ORDER BY c.relname;

-- Ownership evidence fields and workspace columns, if any.
SELECT table_name,column_name,data_type,is_nullable
FROM information_schema.columns
WHERE table_schema='public'
  AND table_name IN ('affiliate_conversions','affiliate_commissions','affiliate_payouts','affiliate_expenses')
  AND (column_name IN ('id','direction_id','workspace_id','created_by','owner_id','user_id','conversion_id','payout_id','click_id','campaign_id','offer_id','network_id'))
ORDER BY table_name,ordinal_position;

-- Existing foreign keys: confirms whether references include workspace keys.
SELECT conrelid::regclass AS table_name,conname,pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE contype='f'
  AND conrelid IN ('public.affiliate_conversions'::regclass,'public.affiliate_commissions'::regclass,'public.affiliate_payouts'::regclass,'public.affiliate_expenses'::regclass)
ORDER BY 1,2;

-- Direction-based RLS policy inventory; no policy is changed.
SELECT c.relname AS table_name,p.polname,p.polcmd,
       pg_get_expr(p.polqual,p.polrelid) AS using_expression,
       pg_get_expr(p.polwithcheck,p.polrelid) AS check_expression
FROM pg_policy p
JOIN pg_class c ON c.oid=p.polrelid
JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public'
  AND c.relname IN ('affiliate_conversions','affiliate_commissions','affiliate_payouts','affiliate_expenses')
ORDER BY c.relname,p.polname;

-- Personal payout data must remain separate and user-owned.
SELECT c.relname AS table_name,c.relrowsecurity,c.relforcerowsecurity,
       pg_get_userbyid(c.relowner) AS table_owner
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public'
  AND c.relname IN ('user_affiliate_payout_profiles','user_financial_instruments')
ORDER BY c.relname;

ROLLBACK;
