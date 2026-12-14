# ACAT 3A.23 — Worker Preview Pipeline Isolation

**Status:** deployment-surface audit and fail-closed gate implemented; Cloudflare settings intentionally unchanged.
**Base:** ACAT 3A.22 exact verified candidate head.
**Objective:** separate Pages delivery from Worker source/build/deploy, and distinguish preview endpoint types.

## Verified Cloudflare + GitHub evidence (2026-12-14)

### Repository evidence
The exact repository tree for the 3A.22 head contains the web application, \`react-app/\`, Supabase Edge Functions, SQL migrations, ACAT scripts and documentation. It contains no \`wrangler.toml\`, \`wrangler.json\`, \`wrangler.jsonc\`, Worker source entrypoint or dedicated Worker source directory.

### Cloudflare Pages
The existing Pages project \`kapay-revenue-os\` uses the React application root \`react-app\`; its Preview for the 3A.22 exact head succeeded. Pages is not the Worker artifact.

### Cloudflare Workers Builds Git integration
Read-only API configuration for Worker \`kapay-revenue-os-deploy\` reports:
- connected GitHub repository: \`gluetechconclave-cell/kapay-revenue-os-deploy\`;
- branch at inspection: \`feature/acat-3a22-persistent-runtime-recovery-engine\`;
- root directory: \`/\`;
- build command: empty;
- deploy command in \`production_settings\`: \`npx wrangler preview\`;
- automatic builds: enabled;
- Workers Builds PR previews: disabled;
- no separate \`previews_base_config\` returned;
- environment variables list empty (secret values are not queried).

The exact build log reports that Wrangler 4.173.1 cannot run \`wrangler preview\` because the cloned repository has no Wrangler configuration containing a \`previews\` block. The build stopped before deployment. This is a configuration/source-of-truth mismatch, not a Pages failure.

### Deployed Worker is a separate artifact
The existing deployed Worker \`kapay-revenue-os-deploy\` remains present. The Cloudflare architecture inspection reports its deployed version and a version-preview endpoint. That endpoint is not the same thing as Cloudflare Workers Builds Git-integration PR previews. The two preview concepts must not be conflated.

## Root cause and decision

This is not safely fixed by adding an empty Wrangler config at repository root. The inspected repository does not contain the Worker implementation or a declared entrypoint. A synthetic config would make the build command progress only to another missing-source or incorrect-deployment state, and might couple the Pages application repo to a Worker that is currently deployed independently.

The Git integration also stores \`wrangler preview\` under \`production_settings\`, while Workers Builds previews are disabled and no separate preview configuration exists. A preview command must never be the production deploy command.

**Decision: HOLD all Cloudflare Build settings changes** until the authoritative Worker source is identified and version-controlled. No Worker deployment, binding, route, preview toggle, build token, secret or production setting was changed in this stage.

## Target topology (single source, separate build surfaces)

- **Pages surface:** existing React root \`react-app/\`; retain its existing Pages build configuration.
- **Worker surface:** use one authoritative Worker source directory/repository only after recovering the deployed source and confirming ownership. Do not create a duplicate Worker or fork the source without provenance.
- **Worker preview:** dedicated \`previews_base_config\`, preview-only deploy command and branch policy; enable only after the Worker root contains a valid Wrangler config with a \`previews\` block and a real entrypoint.
- **Worker production:** separate \`production_settings\` with a production deploy command, production branch restricted to \`main\`, explicit approval gate and verified rollback.
- **Supabase:** remain data/auth plane; no DDL, RLS or function changes are part of this pipeline repair.
- **External APIs:** adapters remain capability-scoped; a build pipeline does not inherit application credentials or provider write authority.

## Fail-closed audit contract

\`scripts/acat-deployment-surface-audit.rb\` accepts a sanitized, read-only evidence envelope and reports:
- missing Wrangler config or Worker entrypoint;
- automatic builds without Worker source;
- disabled or incomplete Worker Build preview configuration;
- preview command incorrectly placed in production settings;
- shared Pages/Worker build root;
- mismatch between deployed Worker version-preview and Git PR preview semantics.

The audit is offline and does not call Cloudflare, inspect credentials or change settings. The schema and tests make these invariants reproducible in CI.

## Recovery sequence

1. Identify the authoritative source of the currently deployed Worker. Retrieve it through the approved Cloudflare export/backup path or original source repository, preserving provenance and checking bindings/compatibility.
2. Compare exported source with deployed version metadata; review secrets/bindings separately without copying secret values into Git.
3. Add the single source to a dedicated Worker root or connect the original repository. Do not invent an entrypoint.
4. Add and validate Wrangler config with preview configuration; run local static checks and preview-only CI.
5. Configure Workers Builds preview settings independently from production settings.
6. Verify PR preview URL, Worker behavior, logs and rollback.
7. Only after review, configure production deploy command and branch protection; production deployment still requires explicit approval.

## Acceptance

- Eleven offline audit tests pass.
- Ruby syntax and JSON Schema parse pass.
- CI reports the current live configuration as **blocked**, not falsely green.
- No Cloudflare or Supabase mutations occur.
- The PR remains Draft until the authoritative Worker source and deployment ownership are established.

**Engineering principle:** one codebase per deployable artifact; separate roots, commands, environments and approvals; never let a successful Pages preview certify a Worker deployment.
