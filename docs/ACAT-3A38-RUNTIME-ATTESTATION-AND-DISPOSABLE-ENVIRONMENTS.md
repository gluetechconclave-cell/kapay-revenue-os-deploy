# ACAT 3A.38 — Federated Runtime Attestation & Disposable Environment Gate

**Status:** Draft / offline attestation evaluator.  
**Base:** 3A.37 Execution Sandbox & Side-Effect Firewall.

## Objective

Introduce a proof-carrying boundary between a safe-to-review operation plan and any future isolated runtime. The gate consumes a 3A.37 shadow-eligible report, a provider-issued environment attestation and a distinct independent-verifier report. It evaluates the declarations; it does not create or probe an environment.

## Attestation contract

The environment statement binds:
- immutable source report digest and correlation ID;
- environment/run identity, issuer and validity interval;
- disposable environment and ephemeral identity;
- deny-all network egress and provider dispatch;
- explicit production-access denial and absence of credential material;
- disabled persistent storage and execution;
- narrow resource allowlist;
- bounded cleanup TTL and cleanup guarantee;
- attestation digest and external signature-verification result.

An independent verifier must be distinct, explicitly independent, pass the same attestation digest and provide its own report digest. A verifier quarantine propagates.

## Decisions

- `eligible_for_isolated_shadow_review`: all static evidence gates pass; still no runtime or execution permission.
- `hold`: missing, stale, mismatched, untrusted or incomplete evidence.
- `quarantine`: production access, credential material or independent-verifier quarantine.

## Evidence and cryptographic limits

SHA-256 binds canonical report content but does not authenticate its issuer. This evaluator does not verify public-key signatures, certificate chains, provider identity, network isolation, cleanup behavior or runtime state. `signature_verified` is an externally supplied attestation and must be backed by a separately audited verifier in a real integration. The independent reviewer is also represented by an input assertion; independence must be established by governance outside this offline script.

## Federated and Q-Branch model

Candidate providers may produce attestations in isolated Q-Branches using the same schema and adversarial fixtures. Compare containment, reproducibility, cleanup evidence, trace completeness, cost and latency only when independently measured. Transfer only reviewed schemas, adapters and test fixtures. Never transfer credentials, identity, trust, budget or execution authority. Reuse the existing ACAT Integration Registry, Capability Graph, authorization gate, replay ledger and 3A.37 side-effect firewall.

## Cloudflare deployment topology finding

The repository README describes the application as a static Cloudflare Pages deployment: no build command, root output directory. The separate Cloudflare Workers Builds configuration currently targets the same repository but invokes `npx wrangler preview`, has an empty build command and disables the Builds Previews setting. The actual Wrangler error is specifically that no `previews` block exists in a Wrangler config. The repository root has no Wrangler config or Worker entrypoint in the inspected tree. This indicates a deployment-surface mismatch: a static Pages site is being sent through a Workers preview build command. Do not fix this by adding an arbitrary Worker config or enabling a build flag. First decide whether this repository remains Pages-only or contains a separately scoped Worker package; then configure the matching product/build pipeline. No Cloudflare configuration was changed in this stage.

## Self-improvement principle

ACAT's controlled evolution is a reproducible engineering process: observe failures, record provenance, formulate competing hypotheses, test isolated variants against identical fixtures, compare measured outcomes, perform adversarial review, and promote only versioned artifacts after approval. This is not literal model self-replication or modification of the underlying GPT weights. "Quantum replication" is used as a metaphor for parallel Q-Branch hypothesis testing and verified transfer.

## Explicit non-actions

No environment is created, no code is executed, no network/provider call is made, no credentials are used, no database or persistent state is written, no cleanup is run, no deployment is performed and no production resource is accessed.

## Next admission requirements

A real runtime integration requires a separately approved provider adapter, independently verifiable signed attestations, disposable runner proof, network-deny enforcement, ephemeral identity, resource allowlists, immutable logs, replay protection, cleanup evidence, cost ceilings, a kill switch, chaos tests and verified rollback. A passing offline report alone cannot authorize it.
