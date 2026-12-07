-- KAPAY tenant migration preflight — READ ONLY
-- Purpose: rerun ownership, graph and policy checks immediately before any non-production backfill.
-- Safe for inspection only. No DDL, DML, secrets, or row-level personal values are returned.
BEGIN READ ONLY;

-- 1) Identity and workspace baseline.
SELECT
  (SELECT count(*) FROM auth.users) AS auth_users,
  (SELECT count(*) FROM public.profiles) AS profiles,
  (SELECT count(*) FROM private.user_roles) AS global_roles,
  (SELECT count(*) FROM private.direction_memberships) AS direction_memberships,
  (SELECT count(DISTINCT user_id) FROM private.direction_memberships) AS membership_users,
  (SELECT count(*) FROM information_schema.columns
   WHERE table_schema='public' AND column_name='workspace_id') AS public_workspace_id_columns,
  (SELECT count(*) FROM pg_constraint
   WHERE contype='f' AND connamespace='public'::regnamespace) AS public_foreign_keys;

-- 2) CRM ownership evidence; aggregates only.
SELECT 'accounts' AS table_name, count(*) AS rows,
       count(*) FILTER (WHERE created_by IS NULL) AS null_owner_rows,
       count(DISTINCT created_by) AS distinct_creators
FROM public.accounts
UNION ALL
SELECT 'contacts', count(*),
       count(*) FILTER (WHERE created_by IS NULL),
       count(DISTINCT created_by)
FROM public.contacts;

SELECT
  count(*) AS contacts_with_account,
  count(*) FILTER (WHERE a.id IS NULL) AS orphaned_account_links,
  count(*) FILTER (WHERE c.created_by IS DISTINCT FROM a.created_by) AS creator_mismatches
FROM public.contacts c
LEFT JOIN public.accounts a ON a.id=c.account_id
WHERE c.account_id IS NOT NULL;

-- 3) User ownership and direction coverage for operational records.
SELECT 'leads' AS table_name, count(*) AS rows,
       count(*) FILTER (WHERE owner_id IS NULL) AS null_owner_rows,
       count(DISTINCT owner_id) AS distinct_owners,
       count(DISTINCT direction_id) AS directions
FROM public.leads
UNION ALL
SELECT 'opportunities', count(*),
       count(*) FILTER (WHERE owner_id IS NULL),
       count(DISTINCT owner_id),
       count(DISTINCT direction_id)
FROM public.opportunities
UNION ALL
SELECT 'tasks', count(*),
       count(*) FILTER (WHERE created_by IS NULL),
       count(DISTINCT created_by),
       count(DISTINCT direction_id)
FROM public.tasks
UNION ALL
SELECT 'activities', count(*),
       count(*) FILTER (WHERE created_by IS NULL),
       count(DISTINCT created_by),
       count(DISTINCT direction_id)
FROM public.activities
UNION ALL
SELECT 'delivery_projects', count(*),
       count(*) FILTER (WHERE owner_id IS NULL),
       count(DISTINCT owner_id),
       count(DISTINCT direction_id)
FROM public.delivery_projects;

-- 4) Direction membership versus actual records.
SELECT d.code,
       d.is_active,
       (SELECT count(*) FROM private.direction_memberships m WHERE m.direction_id=d.id) AS ordinary_memberships,
       (SELECT count(*) FROM public.leads x WHERE x.direction_id=d.id) AS leads,
       (SELECT count(*) FROM public.opportunities x WHERE x.direction_id=d.id) AS opportunities,
       (SELECT count(*) FROM public.tasks x WHERE x.direction_id=d.id) AS tasks,
       (SELECT count(*) FROM public.activities x WHERE x.direction_id=d.id) AS activities,
       (SELECT count(*) FROM public.delivery_projects x WHERE x.direction_id=d.id) AS projects
FROM public.directions d
ORDER BY d.code;

-- 5) CRM and operations relationship integrity.
SELECT
  (SELECT count(*) FROM public.contacts c LEFT JOIN public.accounts a ON a.id=c.account_id
   WHERE c.account_id IS NOT NULL AND a.id IS NULL) AS orphaned_contact_accounts,
  (SELECT count(*) FROM public.leads l LEFT JOIN public.accounts a ON a.id=l.account_id
   WHERE l.account_id IS NOT NULL AND a.id IS NULL) AS orphaned_lead_accounts,
  (SELECT count(*) FROM public.leads l LEFT JOIN public.contacts c ON c.id=l.contact_id
   WHERE l.contact_id IS NOT NULL AND c.id IS NULL) AS orphaned_lead_contacts,
  (SELECT count(*) FROM public.opportunities o LEFT JOIN public.accounts a ON a.id=o.account_id
   WHERE o.account_id IS NOT NULL AND a.id IS NULL) AS orphaned_opportunity_accounts,
  (SELECT count(*) FROM public.opportunities o LEFT JOIN public.contacts c ON c.id=o.contact_id
   WHERE o.contact_id IS NOT NULL AND c.id IS NULL) AS orphaned_opportunity_contacts,
  (SELECT count(*) FROM public.touchpoints t LEFT JOIN public.accounts a ON a.id=t.account_id
   WHERE t.account_id IS NOT NULL AND a.id IS NULL) AS orphaned_touchpoint_accounts,
  (SELECT count(*) FROM public.touchpoints t LEFT JOIN public.contacts c ON c.id=t.contact_id
   WHERE t.contact_id IS NOT NULL AND c.id IS NULL) AS orphaned_touchpoint_contacts,
  (SELECT count(*) FROM public.activities x LEFT JOIN public.accounts a ON a.id=x.account_id
   WHERE x.account_id IS NOT NULL AND a.id IS NULL) AS orphaned_activity_accounts,
  (SELECT count(*) FROM public.activities x LEFT JOIN public.contacts c ON c.id=x.contact_id
   WHERE x.contact_id IS NOT NULL AND c.id IS NULL) AS orphaned_activity_contacts,
  (SELECT count(*) FROM public.delivery_projects x LEFT JOIN public.accounts a ON a.id=x.account_id
   WHERE a.id IS NULL) AS orphaned_project_accounts;

-- 6) Affiliate legacy classification and relationship integrity.
SELECT d.code,
       count(*) AS affiliate_rows,
       count(*) FILTER (WHERE created_by IS NULL) AS rows_without_creator
FROM public.directions d
JOIN (
  SELECT direction_id, created_by FROM public.affiliate_advertisers
  UNION ALL SELECT direction_id, created_by FROM public.affiliate_applications
  UNION ALL SELECT direction_id, created_by FROM public.affiliate_campaigns
  UNION ALL SELECT direction_id, created_by FROM public.affiliate_content
  UNION ALL SELECT direction_id, created_by FROM public.affiliate_networks
  UNION ALL SELECT direction_id, created_by FROM public.affiliate_offers
  UNION ALL SELECT direction_id, created_by FROM public.affiliate_programs
  UNION ALL SELECT direction_id, NULL::uuid FROM public.affiliate_payout_routes
) x ON x.direction_id=d.id
GROUP BY d.code
ORDER BY d.code;

SELECT
  (SELECT count(*) FROM public.affiliate_campaigns c
   LEFT JOIN public.affiliate_offers o ON o.id=c.offer_id
   WHERE c.offer_id IS NOT NULL AND o.id IS NULL) AS orphaned_campaign_offers,
  (SELECT count(*) FROM public.affiliate_offers o
   LEFT JOIN public.affiliate_programs p ON p.id=o.program_id
   WHERE o.program_id IS NOT NULL AND p.id IS NULL) AS orphaned_offer_programs,
  (SELECT count(*) FROM public.affiliate_programs p
   LEFT JOIN public.affiliate_networks n ON n.id=p.network_id
   WHERE p.network_id IS NOT NULL AND n.id IS NULL) AS orphaned_program_networks,
  (SELECT count(*) FROM public.affiliate_applications a
   LEFT JOIN public.affiliate_programs p ON p.id=a.program_id
   WHERE a.program_id IS NOT NULL AND p.id IS NULL) AS orphaned_application_programs,
  (SELECT count(*) FROM public.affiliate_applications a
   LEFT JOIN public.affiliate_networks n ON n.id=a.network_id
   WHERE a.network_id IS NOT NULL AND n.id IS NULL) AS orphaned_application_networks;

-- 7) Current CRM authorization policy names and predicates.
SELECT tablename, policyname, cmd, roles, qual, with_check
FROM pg_policies
WHERE schemaname='public' AND tablename IN ('accounts','contacts')
ORDER BY tablename, policyname;

-- 8) Confirm current RLS state and table coverage.
SELECT c.relname AS table_name,
       c.relrowsecurity AS rls_enabled,
       c.relforcerowsecurity AS force_rls
FROM pg_class c
JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relkind IN ('r','p')
ORDER BY c.relname;

COMMIT;
