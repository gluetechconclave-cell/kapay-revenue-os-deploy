# G40 — Canonical immutable commission terms decision

**Decision status:** canonical target contract selected for the next implementation stage.  
**Classification:** architecture decision only; not executable SQL, not a migration, not applied to Supabase.  
**Supersedes:** the competing G7/G30 proposals as release-direction ambiguity. The historical drafts remain unchanged for traceability.

## 1. Decision

Adopt the **G30 effective-dated timeline and resolver semantics** as the canonical model, using the G7 business-evidence and calculation-control fields where they are compatible.

The canonical table name for the future migration is `public.affiliate_commission_terms_versions`. The canonical append-only revocation relation is `public.affiliate_commission_terms_revocations`.

This is one model, not two migrations. G7 is retained as historical design evidence; it must not be applied alongside G30.

## 2. Canonical version model

Each row has a workspace + program + optional offer scope:

- `workspace_id`, `program_id`, optional `offer_id`;
- `version_no`, `status` (`draft` or `approved` only), `effective_from`;
- `commission_type`, `commission_value`, `currency`, `basis`;
- `rounding_mode` fixed to `half_up`, `precision`;
- optional `minimum_basis_amount` and `maximum_commission_amount`;
- `adjustment_policy`: `pro_rata`, `full_on_any_adjustment`, `full_on_full_reversal`, or `manual_review`;
- `terms_source_url` (optional) and `evidence_digest` (required before approval);
- immutable creator and independent reviewer/approval timestamp.

The G7 `allow_reversals` boolean is not carried forward: it is too coarse to express the G34 adjustment policies. G34 policy is explicit and copied into the immutable conversion/commission calculation snapshot.

## 3. Effective-time rules

- No mutable `effective_to`; intervals are derived as `[effective_from, next effective_from)` within one exact scope.
- Separate partial unique indexes cover version number and effective start for program-level rows (`offer_id IS NULL`) and offer-level rows.
- Approval is serialized per exact workspace/program/offer scope. Two competing approvals cannot create ambiguous ordering.
- **V1 prohibits retroactive approval:** `effective_from` cannot precede the approval timestamp. Historical corrections require a separately reviewed compensating/recalculation process; they cannot silently rewrite finalized conversions.
- Resolver selects the latest approved version in the exact scope with `effective_from <= occurred_at`, then checks revocation.
- Offer-specific terms require an exact offer-specific version. No implicit fallback to program-level terms.
- A revoked latest applicable version resolves to **no terms**; it never falls back to an older version. The event is quarantined for review.
- Revocation is a separate append-only row with actor, reason and `effective_at >= effective_from`. Revocation does not alter already finalized commission snapshots.

## 4. Calculation v1

- `fixed` means a fixed commission per qualifying event and requires `basis = qualified_event`.
- `percentage` means a percentage of a sale amount and requires `basis = sale_amount`.
- Percentage basis currency must equal terms currency. Fixed commission is denominated in terms currency. No automatic FX or cross-currency aggregation.
- Amounts use `numeric(20,8)`; round once using half-up to the versioned precision (0–4 decimal places).
- `minimum_basis_amount` is a qualification threshold for percentage calculations; below it the event is not commissionable.
- `maximum_commission_amount` caps the computed commission in the same currency.
- A lead/qualified event with no sale amount must not be assigned an invented cart value. It can only use an explicitly configured fixed-per-qualified-event term.
- Every finalization stores the selected terms version, basis amount/currency, unrounded result, rounded result, calculation version and the adjustment policy snapshot.

## 5. Tenant and privilege invariants

- Program and optional offer must be owned by the same workspace; use composite foreign keys, never direction/email/user-metadata inference.
- Terms and revocation tables use RLS + FORCE RLS. Browser users may read only workspace-visible terms; no browser role can approve, revoke or write finalized finance data.
- Draft creation/edit and approval are separate capabilities. Approval requires an independent reviewer and a dedicated trusted permission; ordinary owner/admin roles do not inherit `commissions.approve` from the current role matrix.
- Approval/revocation RPCs live in `private`, use SECURITY DEFINER with empty search_path, schema-qualified references and narrow grants.
- Approved versions and revocations are append-only. A changed formula creates a new version.
- Conversion finalization and commission insertion remain one atomic server-side transaction with provider-scoped idempotency and audit.
- G33 gross refund/chargeback events and G34 commission-recovery deltas remain separate append-only ledgers. G34 consumes the immutable adjustment-policy snapshot; it does not edit the original commission or execute payouts.

## 6. G41 implementation and test gates

Before any executable migration draft is considered complete, G41 must provide:

1. A full schema draft with preflight, parent composite keys, grants, RLS/FORCE RLS, private approval/revocation RPCs, immutable-row triggers and rollback notes.
2. Two-session approval races for duplicate effective starts and competing version numbers.
3. Maker-checker tests, including self-approval denial and unauthorized-role denial.
4. Exact event-time boundary tests, future-effective versions, revocation before/at/after boundaries, and no-fallback-on-revoked-latest behavior.
5. Fixed and percentage formula tests, currency mismatch, threshold, cap, half-up rounding and nullable lead basis.
6. Cross-workspace program/offer FK rejection and two-workspace resolver isolation.
7. Snapshot linkage tests proving later offer/program edits cannot change finalized historical commission or G34 adjustment policy.

## 7. Release boundary

G40 does not create a migration or write to a database. G7/G30 SQL sketches remain in `docs/sql/`. No live schema, financial row, commission, payout, provider, secret, Cloudflare setting, deployment or paid resource is changed.

**Decision:** G30 is the canonical temporal/approval model, enriched by selected G7 evidence and calculation fields. G41 is the next implementation stage; staging and Production remain NO-GO until the separate release gates pass.
