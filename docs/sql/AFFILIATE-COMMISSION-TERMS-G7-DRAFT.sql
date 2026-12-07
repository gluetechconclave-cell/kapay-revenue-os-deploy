-- G7 REVIEW-ONLY DDL sketch. NOT executable against current Production.
-- Requires workspace-owned affiliate_programs, affiliate_offers and clicks first.
-- This file intentionally lives in docs/sql/, not supabase/migrations/.

-- 1) Immutable approved terms versions.
create table public.affiliate_commission_terms_versions (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null,
  program_id uuid not null,
  offer_id uuid,
  version_no integer not null check (version_no > 0),
  status text not null check (status in ('draft','approved','superseded','revoked')),
  effective_from timestamptz not null,
  effective_to timestamptz,
  commission_type text not null check (commission_type in ('fixed','percentage')),
  commission_value numeric(20,8) not null check (commission_value >= 0),
  currency char(3) not null check (currency ~ '^[A-Z]{3}$'),
  basis text not null check (basis in ('sale_amount','qualified_event')),
  rounding_mode text not null default 'half_up' check (rounding_mode='half_up'),
  precision smallint not null check (precision between 0 and 4),
  minimum_basis_amount numeric(20,8),
  maximum_commission_amount numeric(20,8),
  allow_reversals boolean not null default true,
  terms_source_url text,
  evidence_digest char(64),
  approved_by uuid,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  notes text,
  unique (workspace_id,id),
  check (effective_to is null or effective_to > effective_from),
  check (minimum_basis_amount is null or minimum_basis_amount >= 0),
  check (maximum_commission_amount is null or maximum_commission_amount >= 0),
  check ((status='approved' and approved_by is not null and approved_at is not null)
      or status<>'approved')
);

-- Workspace/program/offer FKs must be added only after corresponding unique
-- (workspace_id,id) keys exist on the tenant-owned parent tables.
-- Null offer scope needs two partial unique indexes in the implementation:
-- (workspace_id,program_id,version_no) WHERE offer_id IS NULL
-- (workspace_id,program_id,offer_id,version_no) WHERE offer_id IS NOT NULL.

-- 2) Prevent overlapping approved terms in the same scope using a GiST exclusion
-- constraint over tstzrange(effective_from,effective_to,'[)') after btree_gist
-- is approved for the target Supabase environment. A trigger/RPC alternative
-- must serialize approvals and check overlap if the extension is unavailable.

-- 3) Proposed conversion/commission additions (do not run until ownership mapping
-- and composite parent keys are approved).
-- affiliate_conversions:
--   workspace_id uuid NOT NULL
--   provider_key text NOT NULL
--   provider_event_id text NOT NULL
--   click_ref text NOT NULL
--   terms_version_id uuid NOT NULL
--   basis_amount numeric(20,8)
--   basis_currency char(3)
--   calculated_commission_amount numeric(20,8)
--   calculated_commission_currency char(3)
--   calculation_version text NOT NULL
--   finalized_at timestamptz NOT NULL
--   UNIQUE(workspace_id,provider_key,provider_event_id)
--   FOREIGN KEY(workspace_id,click_id) REFERENCES affiliate_clicks(workspace_id,id)
--   FOREIGN KEY(workspace_id,terms_version_id)
--     REFERENCES affiliate_commission_terms_versions(workspace_id,id)
--
-- affiliate_commissions:
--   workspace_id uuid NOT NULL
--   terms_version_id uuid NOT NULL
--   basis_amount numeric(20,8)
--   basis_currency char(3)
--   calculation_version text NOT NULL
--   calculation_evidence jsonb NOT NULL -- allowlisted normalized evidence only
--   UNIQUE(workspace_id,conversion_id)
--   FOREIGN KEY(workspace_id,conversion_id)
--     REFERENCES affiliate_conversions(workspace_id,id)
--
-- 4) RLS: FORCE ROW LEVEL SECURITY, policies use active workspace membership +
-- finance/manager permission. No anon/authenticated INSERT to financial ledger.
-- Browser reads only through workspace-safe SELECT policies or security_invoker views.
-- Server finalizer is a narrowly scoped SECURITY DEFINER RPC with fixed search_path,
-- no caller-supplied workspace_id, no dynamic SQL and no payout capabilities.
--
-- 5) All approved terms and financial ledger changes are append-only. Revocation
-- blocks future calculations but never rewrites already finalized commissions.
