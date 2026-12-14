# ACAT 3A.18 — Shadow Evaluation & Adaptive Learning

**Status:** prototype in a stacked Draft PR; exact-head CI pending.  
**Execution:** offline, paired, report-only shadow evaluation.  
**Infrastructure:** existing GitHub repository and committed 3A.15 evidence snapshot only.

## Mission note — how ACAT should improve itself

The design intent is not to maximize autonomy for its own sake. ACAT should become more useful by making its reasoning and operational decisions measurable, reproducible and economical. It should prefer evidence over confidence, controlled experiments over unverified self-modification, and capability transfer over copying identities or privileges.

External services are specialized cognitive satellites, not extensions of the core's authority. GitHub contributes source provenance and lifecycle events; Cloudflare contributes delivery and edge-runtime evidence; Supabase contributes structured state and identity/data services. Research, documentation, browser, analytics and domain-specialist systems may add knowledge, but each must remain behind a bounded contract. A connector available in an assistant session is not proof that it is installed in the deployed ACAT runtime.

**Quantum replication** is defined operationally: parallel isolated hypotheses share frozen fixtures; an independent evaluator compares them; only a verified capability, contract and test suite may be transferred. Credentials, customer data, identities, risk budgets and privileged scopes are never replicated.

## What 3A.18 adds

The shadow evaluator runs the existing 3A.17 evaluator twice over the same evidence snapshot:
1. **Baseline:** snapshot only, without lifecycle events.
2. **Event-enriched:** the same snapshot plus sanitized 3A.16 event envelopes.

It compares decision status and failure-signal counts. A changed decision is not automatically an improvement. A failure-like signal is a candidate for review, not ground truth.

Optional adjudications let a reviewer label individual event IDs as actual failure / not failure. Only with explicit labels does the report calculate TP, FP, FN, TN, precision and recall. Without labels, calibration is explicitly uncalibrated. Metrics from small or biased samples must not be generalized.

Evaluation duration is reported separately as a non-deterministic measurement and excluded from deterministic report identity. No provider calls or writes occur.

## Experimental protocol

1. Freeze the evidence snapshot, event fixture set and evaluator version.
2. Record baseline-only and event-enriched outputs for the same evaluation timestamp.
3. Independently adjudicate a representative sample and preserve label provenance.
4. Report precision/recall only for that adjudicated sample; inspect false positives and false negatives separately.
5. Compare decision changes, signal counts, event delivery-lag evidence and evaluation duration.
6. Repeat across varied fixtures and time windows; never promote on a single run.
7. Record accepted/rejected hypotheses, regressions and rollback evidence.

## Promotion gates

- Exact-head CI passes for the stacked PR chain.
- Contract/schema tests pass, including duplicate labels, unknown event IDs, malformed events and unlabelled samples.
- Independent review confirms labels and source provenance.
- Precision/recall have adequate sample size and stable confidence intervals before thresholds are proposed.
- No automatic remediation, deployment, provider mutation, database write, paid fallback or scope expansion.
- Owner approval is required for merge, runtime activation and later privileged actions.

## Known limitations

- The committed snapshot and synthetic events are not a statistically representative production dataset.
- The 3A.16 observer is not active until its workflow reaches the repository default branch.
- Cloudflare deployment/check event delivery has not been established as a reliable event stream.
- This evaluator measures decision deltas and local evaluation duration, not end-to-end operational latency or monetary cost.
- Supabase security findings remain review items; 3A.18 does not change Auth, RLS, migrations or Edge Functions.

## Next experiment

Build a reviewed historical fixture set from sanitized, authorized evidence; then run repeated paired evaluations and calculate confidence intervals for adjudicated precision/recall. Keep provider integrations read-only until evidence quality, data boundaries, cost and rollback are independently approved.

**Doctrine:** improve the quality of the improvement loop before increasing the system's authority.
