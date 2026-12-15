# ACAT 3A.55 — Federated Evidence Binding & Readiness Gate

**Status:** isolated offline candidate; no provider execution.
**Parent:** 3A.54 exact HEAD after integration crosswalk.
**Purpose:** compose existing contracts into one fail-closed decision without creating another trust store, event bus, queue, ledger or adapter runtime.

## Why this stage exists

ACAT already has specialized components for runtime evidence (3A.48), cross-satellite correlation (3A.49), task history (3A.51), policy (3A.52), adapter declarations (3A.53), recovery planning (3A.54), cryptographic attestation (3A.40) and trust continuity (3A.41). The missing integration seam is a deterministic gate that verifies these component outputs refer to the same task, provider, target, environment and current evidence.

3A.55 is a **composition gate**, not a replacement implementation. It invokes the existing offline validators and rejects a decision if any input is stale, contradictory, untrusted, mismatched or unsafe.

## Composition

`3A.48 RUNTIME EVIDENCE → 3A.40 SIGNED PROVIDER ATTESTATION → 3A.41 TRUST CONTINUITY → 3A.53 ADAPTER CONTRACT → 3A.51 TASK LEDGER → 3A.52 POLICY → 3A.54 EVENT PLAN → 3A.55 BINDING GATE`

3A.49 remains the explicit cross-provider correlation component. 3A.21 remains the transactional outbox/inbox contract. 3A.31 remains the shadow replay/idempotency analysis. None is duplicated here.

## Binding invariants

- Recompute the runtime evidence digest through 3A.48; never trust a caller-supplied digest alone. Bind that digest, resource ID and request ID into the provider-signed 3A.40 evidence envelope.
- Recompute the signed provider evidence verification through 3A.40 and the signed trust registry/revocation snapshot through 3A.41. Their keysets and revocation sets must match; shadow-review eligibility is not execution authority.
- Revalidate the adapter manifest through 3A.53; v1 adapters remain disabled by default.
- Reverify the complete task event chain through 3A.51; task identity, digest, correlation and idempotency key must bind to the request.
- Recompute the policy result through 3A.52 from the same request and normalized evidence. A copied or mismatched decision is not accepted.
- Recompute the event plan through 3A.54; only a first-delivery read-only candidate is eligible in this stage. Retry, reconciliation and quarantine remain non-executable outcomes.
- Provider, resource, capability, scopes, data classification, cost tier and environment must match across all component inputs.
- Production, write, financial, permission-changing, customer-visible and paid operations are never admitted by this v1 gate.
- Any component report claiming execution, provider mutation, authority transfer or production approval invalidates the composition.

## Decision semantics

- `candidate_for_human_review`: all component contracts recompute successfully and agree. This is a review candidate only.
- `hold`: missing, stale, mismatched, incomplete or non-eligible evidence/policy/ledger/event state.
- `quarantine`: cryptographic tampering or an explicit trust/ledger integrity violation.
- `deny`: policy explicitly denies the requested operation.

No outcome from this gate authorizes execution. The report always sets `authority_granted=false`, `execution=not_executed`, `provider_mutations=false` and `production_approved=false`.

## Live read-only baseline — 2026-12-15

The following facts were observed through connected read-only provider interfaces. They are point-in-time evidence, not permanent health guarantees.

### GitHub
- Canonical repository `gluetechconclave-cell/kapay-revenue-os-deploy` is accessible.
- PR #90 is open, Draft and mergeable; exact HEAD `6ddc258ef8762db8b6bcc87f7ae5605b2197c69c` includes the 3A.54 integration crosswalk.
- On the preceding 3A.54 code HEAD `6b689cb5a5848691d63d34c5f7d6be86f2fa7929`, the dedicated orchestration workflow, application JavaScript validation and browser/endpoint smoke checks completed successfully. The documentation-only crosswalk commit requires its own exact-head checks before promotion.

### Cloudflare
- Pages `kapay-revenue-os` is connected to the canonical repository; production branch is `main`; preview deployments are configured for all branches.
- Its latest canonical production deployment observed in this audit succeeded on main commit `adcea1cd596c150acf5866bf9f977177dda98b6b`. A successful production deployment is not evidence that a feature branch is deployed.
- The React preview project builds from `react-app` with `npm ci && npm run build` to `dist`, and production deployment is disabled. Its preview branch allowlist contains only three named branches; the ACAT feature branch is not included. The latest attempted preview for another ACAT branch was skipped with `branch_config`.
- No allowlist expansion was made. Do not broaden preview branch access as a workaround without reviewing Supabase preview isolation and data-plane safety.
- Four Workers were observed by name: `acat-github-observer`, `kapay-revenue-os-deploy`, `autonomous-crypto-agi-trader`, `saas-admin-template`. This inventory does not prove application call paths or safe bindings.

### Supabase
- Project `kapay-revenue-os` is `ACTIVE_HEALTHY`, PostgreSQL 17; its migration ledger contains 20 entries.
- Edge Functions `affiliate-click` v1 and `affiliate-postback` v2 are active; both report `verify_jwt=false`. This is an observed configuration, not an endorsement of its security.
- Live schema confirms `public.accounts` and `public.contacts` have no `workspace_id` or `direction_id`; their SELECT policies allow any authenticated user via `auth.uid() IS NOT NULL`. This remains a hard NO-GO for multi-tenant CRM production.
- The Supabase advisor reports leaked-password protection disabled and multiple permissive SELECT policies on `public.affiliate_payout_routes`. Additional findings include RLS-enabled private tables without policies and unindexed foreign keys. Do not make a policy or schema change as part of this stage.

### Other satellites
Exa, TinyFish, PostHog, Vercel, n8n, Apps Script, Telegram, Admitad and Rewardful remain capability candidates unless separately observed through an authorized integration. Presence in the tool catalog or documentation is not proof of project-runtime connectivity.

## Q-Branch / “quantum replication”

Run alternative gate implementations in isolated branches against the same synthetic evidence bundle. Compare false-accept rate, fail-closed behavior, provenance coverage, deterministic output, latency and cost. Transfer only verified code, tests and documentation with lineage. Never transfer credentials, private keys, customer data, trust state or production authority.

This is a controlled engineering interpretation of parallel candidates—not literal self-copying, autonomous agency or modification of the underlying model.

## Acceptance criteria

- Strict top-level input schema and bounded evidence fields.
- Every existing component is invoked or independently recomputed; no copied decision is accepted without recomputation.
- Cross-component task/provider/target/environment/scope bindings are enforced.
- Stale evidence, invalid signatures, tampered ledger events, policy mismatch and unsafe operations fail closed.
- A successful result is only `candidate_for_human_review`.
- Synthetic adversarial tests cover mismatched provider, stale evidence, digest tampering, trust tampering, ledger tampering, policy denial, retry state, production, write and scope escalation.
- No network calls, credentials, persistent state, queue, migrations, RLS changes, provider writes, merge, deployment or paid services.

**Engineering position:** the gate should make the whole system more reliable by making its existing components agree—not by creating another component that claims to replace them.


### Single-provider attestation boundary

The 3A.40 evaluator is configured with a minimum of one provider for this per-adapter gate. This means one provider signature can establish integrity and key possession for that provider's observation; it does **not** establish independent corroboration, factual truth or a cross-satellite quorum. Cross-provider linkage, contradictions and independence caveats remain in 3A.49. A future multi-provider mission must run 3A.49 with its explicit quorum policy rather than interpreting this single-adapter gate as consensus.
