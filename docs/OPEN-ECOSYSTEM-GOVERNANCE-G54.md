# G54 — KAPAY Open Ecosystem: product, governance and contribution blueprint

**Status:** architecture and governance proposal committed; no license has been selected or applied.
**Branch:** `feature/tenant-data-mapping`
**Purpose:** make KAPAY independently deployable, portable, extensible and community-friendly without creating vendor lock-in.

## 1. Product promise

KAPAY Revenue OS should help an individual or small team operate a digital business with transparent workflows, measurable economics and responsible automation.

The product promise is built on five guarantees:
1. **Portable:** users can export their business data in documented formats.
2. **Self-hostable:** a documented deployment path uses replaceable infrastructure adapters.
3. **Extensible:** new directions, integrations and automations do not require rewriting the core.
4. **Understandable:** business rules, KPI formulas, permissions and automation actions are inspectable.
5. **Respectful:** no sale of user data, no hidden financial actions, no surprise paid dependencies.

Free-first means no mandatory paid KAPAY subscription for the core. Hosting, AI inference, email, domains, storage, provider APIs and transaction fees may have third-party costs or free-tier limits; the product must disclose these and provide graceful degradation or a self-hosted alternative where practical. Never promise unlimited free compute.

## 2. Architecture boundaries

### Core platform
- Identity and access adapter.
- Direction and workspace domain model.
- CRM and delivery modules.
- Campaign and attribution contracts.
- Revenue/commission ledger contracts.
- Analytics metric registry.
- Automation orchestration and approval gates.
- Audit trail and data export.

### Replaceable adapters
- Database and object storage.
- Authentication provider.
- Hosting/runtime.
- AI model provider or local model.
- Email/messaging.
- Affiliate/advertising networks.
- Payment and settlement providers.
- Analytics/observability.

Adapters must expose stable interfaces and must not leak provider-specific assumptions into core business rules. Provider-specific secrets remain server-side.

### Extension contract
Every extension declares:
- unique identifier, version and maintainer;
- capabilities and requested permissions;
- supported KAPAY API/schema versions;
- data accessed and data written;
- network destinations and secret requirements;
- event subscriptions and retry/idempotency behavior;
- uninstall and data-retention behavior;
- tests, documentation and license compatibility.

Extensions are disabled by default until an authorized administrator reviews permissions. No extension may bypass server-side authorization or call financial actions without explicit approval.

## 3. Direction model

The five directions are configurable data, not hard-coded code branches. Each direction may define:
- display name, code, owner and active state;
- allowed modules and KPI profile;
- workflow templates and automation policies;
- currency/timezone defaults;
- role mapping and reporting scope.

Do not infer or prepopulate the five business names. Their mapping requires confirmation by the project owner and must be represented as versioned configuration.

## 4. Data portability and user control

Minimum export contract:
- CSV for tabular business entities;
- JSON for relationships, settings, event metadata and audit references;
- documented schema version and field dictionary;
- UTC timestamps with original timezone metadata where available;
- ISO currency codes and explicit exchange-rate provenance;
- stable identifiers preserved across export/import;
- clear separation of personal financial instruments and shared workspace data.

Import must support dry-run validation, conflict report, idempotent re-run and rollback/recovery plan. Never export secrets, access tokens, password hashes or raw payment credentials. Provide user-initiated deletion/retention workflows only after legal, audit and financial retention constraints are modeled.

## 5. API and integration standards

- Version public APIs and publish a changelog.
- Use explicit request/response schemas and stable error codes.
- Require server-side authorization for every object access.
- Validate payloads and enforce size/rate limits.
- Use idempotency keys for retried writes and provider callbacks.
- Sign outbound webhooks and verify inbound signatures.
- Include correlation IDs, event IDs and schema versions.
- Document pagination, filtering, rate limits, retry policy and deprecation windows.
- Never expose service-role keys or provider credentials in frontend bundles.

## 6. Community governance

Proposed roles:
- **Maintainer:** owns core architecture and release integrity.
- **Reviewer:** checks code, tests, security and compatibility.
- **Contributor:** submits issues, docs, translations or pull requests.
- **Extension publisher:** maintains an independently versioned module.
- **User/operator:** reports issues and controls local installation/data.

Decision process:
1. Issue describes user problem and measurable outcome.
2. Proposal explains alternatives, privacy/security impact and ongoing costs.
3. Maintainer review plus security review for sensitive changes.
4. Tests and documentation are required with behavior changes.
5. Release notes disclose migrations, permissions and breaking changes.
6. Community feedback is recorded; final merge authority is explicit and auditable.

Avoid governance claims that imply a legally formed foundation, nonprofit or community-owned entity unless one is actually established.

## 7. Security and responsible AI rules

- Least privilege, deny by default, tenant isolation and auditable access.
- Threat model for every new integration and sensitive workflow.
- Responsible disclosure path; do not publish exploitable details before a fix is available.
- AI outputs are recommendations, not facts; show evidence, confidence and data freshness.
- AI must not autonomously approve commissions, initiate payouts, change tax/payment details, make purchases, or send external messages without explicit authorization.
- Human override, pause, audit and rollback controls for automations.
- No training on customer business data by default; any optional data use must be explicit, purpose-limited and documented.

## 8. Licensing decision — intentionally unresolved

Do not add a LICENSE file until the owner explicitly chooses a license and confirms rights to all contributed code/assets.

Options to evaluate with legal advice as appropriate:
- **MIT:** permissive and simple; downstream commercial reuse is broadly allowed, including closed derivatives.
- **Apache-2.0:** permissive with explicit patent grant and notice requirements; often suitable for business-facing developer ecosystems.
- **AGPL-3.0:** copyleft that can require source disclosure for modified network-served versions; stronger reciprocity but may reduce adoption by some businesses.
- **Dual licensing:** may preserve commercial licensing options but requires clear ownership, contributor agreements and legal review.

Recommended evaluation criteria: user freedom, downstream commercial adoption, contributor compatibility, patent treatment, network-use reciprocity, trademark policy and ability to accept external contributions. No recommendation here constitutes legal advice.

Third-party dependencies retain their own licenses. Maintain a dependency/license inventory and reject incompatible or unknown-license assets until reviewed.

## 9. Free-first deployment profile

Document one reproducible reference deployment using existing project infrastructure where possible:
- GitHub for source and review;
- Cloudflare Pages for static frontend preview/hosting;
- existing Supabase project only for the currently supported live architecture;
- separate disposable staging database required before tenant migrations or destructive tests.

A self-hosted profile should be documented separately and avoid implying that Cloudflare/Supabase are mandatory. Publish resource requirements, free-tier caveats, backup responsibility and data residency implications. No automatic signup, paid upgrade or new account creation.

## 10. Documentation set for public release

- Product overview and supported/not-supported feature matrix.
- Quick start and environment setup.
- Architecture and data-flow diagrams.
- API and extension developer guide.
- Role/permission matrix.
- Data export/import and backup/restore guide.
- Security policy and vulnerability reporting.
- Contribution and code review guide.
- Release notes and migration guide.
- Cost transparency and free-tier limits.
- Privacy and data-retention notice.
- License and trademark policy after owner approval.

## 11. Acceptance gates

**G54-A — Ownership:** confirm code/assets ownership and choose license before public open-source designation.

**G54-B — Reproducibility:** clean-room install from documentation with synthetic data.

**G54-C — Portability:** export/import round-trip preserving IDs and relationships.

**G54-D — Extension safety:** permission manifest, server-side enforcement, audit and uninstall test.

**G54-E — Governance:** maintainer/reviewer roles, issue templates, security disclosure route and release policy.

**G54-F — Cost transparency:** inventory mandatory services, free-tier ceilings, optional paid dependencies and self-hosting costs.

**G54-G — Public readiness:** security review, privacy review, docs review and explicit owner approval.

## 12. Current blockers and boundaries

- No license is selected; project is not yet declared open source.
- No verified self-hosted clean-room installation has been performed.
- Workspace/tenant schema and RLS are not yet production-ready.
- G51 KPI definitions and G52 E2E matrix are specifications, not deployed/green systems.
- Existing draft PRs are not merged releases.
- Five direction names and business-specific KPI mappings remain to be confirmed.
- No new accounts, infrastructure, paid dependencies, live data changes, migrations, deployments or financial actions were performed.

## Change log

- Documentation-only G54 open ecosystem blueprint.
- No license file, contributor policy, public governance commitment or trademark grant was created.
- No production infrastructure or data changed.
