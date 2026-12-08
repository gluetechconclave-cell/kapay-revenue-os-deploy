-- G30 REVIEW-ONLY SQL SKETCH. NOT executable against current Supabase.
-- Requires workspace-owned programs/offers and private approval/revocation RPCs.

-- Immutable terms timeline: intervals are derived from ordered effective_from values.
-- Partial unique indexes are needed because offer_id may be NULL.
-- CREATE UNIQUE INDEX ... (workspace_id,program_id,version_no) WHERE offer_id IS NULL;
-- CREATE UNIQUE INDEX ... (workspace_id,program_id,offer_id,version_no) WHERE offer_id IS NOT NULL;
-- CREATE UNIQUE INDEX ... (workspace_id,program_id,effective_from) WHERE offer_id IS NULL;
-- CREATE UNIQUE INDEX ... (workspace_id,program_id,offer_id,effective_from) WHERE offer_id IS NOT NULL;

-- Composite FKs: (workspace_id,program_id) -> programs; optional
-- (workspace_id,offer_id) -> offers. Never accept workspace_id from provider payload.
-- Approval trigger permits draft edits, requires independent reviewer, then
-- blocks all UPDATE/DELETE for approved versions.
-- Revocation is a separate append-only table with unique (workspace_id,terms_version_id),
-- effective_at >= terms.effective_from, actor and reason code.

-- Event-time resolver: select latest approved version for exact workspace/program/offer
-- where effective_from <= occurred_at and no revocation was effective by occurred_at.
-- Select latest version first, then test its revocation. If that latest version is revoked,
-- return no terms; never fall back to an older version. For offer_id use exact offer scope;
-- no implicit fallback to program-level terms. No version => quarantine. Do not fall back
-- to current mutable offer terms.

-- Keep the resolver and approval RPC in private schema, fixed empty search_path,
-- narrow EXECUTE grants, RLS/FORCE RLS on exposed tables. No browser-side approval.