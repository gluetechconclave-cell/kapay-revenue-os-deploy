# ACAT 3A.26 — Build Recipe Attestation & Federated Preview Recovery

**Status:** offline contract candidate; exact provider-side artifact lineage remains unverified.
**Parent:** ACAT 3A.25 Artifact Recovery & Reproducible Build Federation.
**Branch:** `feature/acat-3a26-build-attestation-federation`.

## Objective

Bind an immutable source commit to the workflow execution, build recipe, dependency-lock digest, output directory and artifact manifest. Reconcile that attestation with separately observed deployment metadata. This is an evidence contract, not a deployment controller.

## Contract

- Source identity: canonical repository and full commit SHA.
- Workflow identity: repository-relative workflow path, run ID and attempt.
- Build identity: runner image label, SHA-256 of the build command, SHA-256 of the dependency lock input, normalized output directory.
- Artifact identity: source commit and ACAT 3A.25 manifest digest.
- Attestation: deterministic canonical JSON SHA-256; no timestamps, credentials, environment variable values, customer data or raw command secrets.
- Release authorization is always false in this contract.

The command and dependency inputs are represented by digests, not stored raw. A digest proves integrity of the represented value only when the value's origin is independently trusted; this SHA-256 envelope is not a digital signature and is not equivalent to GitHub artifact attestations/SLSA provenance.

## Federated reconciliation

GitHub Actions is authoritative for source/workflow execution metadata; the build runner produces the artifact manifest; Cloudflare is authoritative for its deployment metadata. Reconciliation checks exact source commit, artifact manifest digest, preview environment and successful deployment status.

A Pages preview does not prove a Workers Builds preview. A deployed Worker version-preview endpoint does not prove that a Git PR preview build ran. No claim is made that `react-app/dist` is the deployed Worker asset output.

## Q-Branch model

- **Q-Lean:** minimal build recipe and artifact manifest.
- **Q-Integrity:** lockfile and command digest verification plus exact source identity.
- **Q-Resilient:** retained evidence, bounded retry and rollback metadata.

Branches compare only synthetic or non-sensitive evidence. They never copy credentials, customer records, OAuth authority or production permissions. Candidate equivalence requires identical source and artifact digests.

## Safety and release gates

- Offline deterministic implementation and synthetic tests only.
- No provider API call from the new script.
- No secret reads or persistence.
- No Cloudflare settings, Worker source, route, binding, token or deployment changes.
- No Supabase DDL/RLS/Auth/function changes.
- No paid fallback.
- Preview reconciliation never sets production authorization.
- Production release requires separate resource-specific owner approval and an independently authorized release process.

## Next evidence required

1. Recover and verify the authoritative Worker source and asset output root.
2. Capture a real build's workflow/run metadata and dependency-lock digest.
3. Generate ACAT 3A.25 manifests from independent clean builds of the same commit.
4. Obtain Cloudflare evidence tied to the same artifact digest; metadata-only version IDs are insufficient.
5. Repair Workers Builds Preview only after source/config provenance is known, keeping Preview and Production commands separate.

**Engineering principle:** provenance is a chain of independently verifiable claims; no single platform's green check substitutes for the complete chain.
