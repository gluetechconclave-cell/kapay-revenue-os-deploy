# ACAT 3A.25 — Artifact Recovery & Reproducible Build Federation

**Status:** implementation candidate; offline manifest and Q-Branch comparison are implemented. No asset was fetched from production, no Worker was deployed, and no Cloudflare build settings were changed.
**Parent:** ACAT 3A.24 Worker Artifact Provenance.
**Branch:** `feature/acat-3a25-reproducible-artifact-federation`.

## 1. CI finding carried forward

PR #40 exact merge candidate showed two failing workflows because the same test asserted that a fully reviewable static-assets artifact must have no findings at all. The audit correctly emits an informational `static_assets_artifact_candidate` finding. The assertion was corrected to reject only critical/blocker/high findings while explicitly requiring the informational finding. This preserves observability without treating information as a release blocker.

## 2. Artifact contract

The manifest generator records, for each regular file:
- normalized relative path;
- byte length;
- SHA-256 digest.

The envelope records the artifact label as descriptive metadata. The content digest deliberately excludes this label so independent Q-Branches can be compared fairly. The digest binds:
- exact full source commit SHA (40 or 64 hexadecimal characters);
- file count and total bytes;
- deterministic sorted file list;
- SHA-256 of canonical JSON excluding the digest field itself.

No timestamps, machine-specific absolute paths, credentials, environment variables or user data enter the manifest. Symlinks and special filesystem objects are rejected. Parent traversal, absolute paths, duplicate paths and altered digests are rejected during validation.

## 3. Q-Branch reproducibility

The comparator accepts independent manifests from isolated candidates:
- **Q-Lean:** minimum reproducible static asset pipeline.
- **Q-Integrity:** strict path/size/digest verification.
- **Q-Resilient:** retained artifact and provenance/rollback metadata.

A candidate set is `identical` only when the complete manifest digests match. Any path addition/removal, byte change, or source commit mismatch results in `drift_detected` and `release_eligible=false`. This is a reproducibility gate, not a deployment action.

## 4. Provider federation contract

The intended chain is:

`GitHub commit → deterministic build → artifact manifest → Cloudflare version/deployment evidence → provenance comparison`

GitHub is authoritative for source identity; the build runner is authoritative for produced files; Cloudflare is authoritative for deployed version/deployment metadata. None of these sources can independently assert the entire chain.

Current limitation: Cloudflare's observed Worker metadata indicates direct asset serving, but no exact deployed asset bundle/manifest was obtained. Thus 3A.25 can compare candidate build outputs, but cannot yet certify equality with production assets. A successful Pages deployment or Worker version-preview URL is not a substitute for deployed asset digest evidence.

## 5. Operational controls

- Offline deterministic tooling only.
- No provider API invocation from the manifest generator.
- No secrets, tokens, credentials or environment variable values read.
- No production deployment, configuration mutation, route/binding update, Supabase DDL/RLS change or paid service.
- Release eligibility is only a technical comparison result; human approval and a separately authorized release pipeline remain mandatory.

## 6. Next gates

1. Confirm PR #40's corrected tests and registry workflow pass at exact head.
2. Recover the canonical asset source and exact output directory.
3. Generate manifests independently for Q-Lean/Q-Integrity/Q-Resilient from the same immutable commit.
4. Compare outputs; investigate all drift.
5. Obtain a trustworthy deployed asset manifest or export/attestation from Cloudflare.
6. Only then propose an isolated Workers Builds Preview root and distinct production command.

**Engineering principle:** reproducibility is a cryptographic comparison of produced artifacts, not confidence in a successful build log. Replicate the build, compare the bytes, preserve provenance, then consider release.
