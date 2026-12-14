# ACAT 3A.24 — Worker Artifact Provenance & Static Asset Source Recovery

**Status:** evidence recovery and fail-closed provenance audit implemented as a candidate; no Cloudflare configuration changed.
**Base:** ACAT 3A.23 exact head `03a1fa81ab73b39d61ff87431a30688d7dd76934`.
**Target:** establish the authoritative source and reproducible build lineage for the deployed `kapay-revenue-os-deploy` Worker before repairing Workers Builds.

## New read-only Cloudflare evidence (2026-12-14)

The Cloudflare Workers API was queried for the deployed Worker `kapay-revenue-os-deploy`:

- The Worker has 42 versions; latest observed version is #42, ID `78372d6c-447c-48ef-a354-5f5d2e82c81a`.
- Version #42 was created 2026-12-08T09:56:06Z with source `wrangler`; metadata says `has_preview=true`.
- Version resources report `script.handlers=null`, `assets.serve_directly=true`, `assets.base_path=/`, and an empty bindings array.
- Version runtime compatibility date is `2026-12-03`, usage model `standard`.
- The current deployment record routes 100% to version #42.
- Read-only settings inspection found no resource bindings. No secret values were requested.
- The script content download returned no usable source text through the connector. This is consistent with an assets-only Worker, but does not independently prove the asset payload or its repository origin.

**Interpretation:** the deployed artifact is best classified as a *static-assets-only candidate*, not a conventional JavaScript API Worker. The exact asset bundle, output directory, source commit and digest relationship remain unproven.

## What this changes

The previous 3A.23 diagnosis correctly identified the missing Wrangler source/configuration in the inspected repository and the broken Workers Builds command. This stage narrows the recovery problem: do not invent a Worker handler. First prove which repository build output produced the deployed static assets.

The existing Pages project uses root `react-app`; the Workers Builds integration uses root `/`. A shared or overlapping build root must not be enabled until the artifact contract is explicit. `react-app/dist` is a candidate path only; no evidence currently proves it matches the deployed Worker assets.

GitHub default-branch code searches for `kapay-revenue-os-deploy` and `wrangler.toml` returned no matching source files. That search is not proof that no source exists in non-default branches, backups or local archives.

## Provenance chain required

A valid release chain must bind all of the following:

1. Canonical repository and immutable commit SHA.
2. Explicit asset build command and locked dependency inputs.
3. Exact output directory.
4. Canonical asset manifest with path, size and SHA-256 for every file.
5. Deployed Cloudflare version/deployment identity.
6. A verified comparison between repository output manifest and deployed artifact manifest, or an equivalent trusted export/import attestation.
7. Separate Preview and Production commands, roots, branch policies and approvals.

No provenance promotion is allowed from a matching project name, successful Pages preview, Worker version preview URL, or Wrangler source label alone.

## Implementation

- `scripts/acat-worker-provenance-audit.rb` classifies the observed artifact shape and checks the provenance chain.
- `tests/acat-worker-provenance-audit-test.rb` uses synthetic fixtures to verify fail-closed behavior, static-assets candidate classification, source commit/digest requirements, root collision detection, production-command separation and no-side-effect guarantees.
- The audit is offline and deterministic. It does not call providers, read credentials, export assets, alter configuration or deploy Workers.

## Q-Branch / quantum replication interpretation

Run candidate asset pipelines as isolated branches with the same deterministic fixture set:

- **Q-Lean:** reproduce the minimum static asset build and manifest.
- **Q-Integrity:** compare complete path/size/SHA-256 manifests and reject missing or extra files.
- **Q-Resilient:** add artifact retention, signed provenance statement and rollback metadata.

Branches may replicate code and synthetic test fixtures, never credentials, production authority, customer data or live asset stores. Promote only a candidate whose output is reproducible and whose provenance is independently verified.

## Decision and release gates

**HOLD** Cloudflare Workers Builds configuration changes, preview enablement, build-token changes and production deploy-command changes until:

- the deployed asset bundle can be exported or otherwise attested;
- the exact repository commit and output directory are established;
- asset manifests match;
- a dedicated non-overlapping Worker build root is selected;
- Preview and Production settings are separated and reviewed.

No Cloudflare configuration, Worker version, route, binding, secret, token, Supabase schema or production deployment was changed.

**Engineering principle:** recover the artifact's identity before reconstructing its pipeline. A static asset deployment must be reproducible as an artifact, not guessed into existence as a Worker source file.
