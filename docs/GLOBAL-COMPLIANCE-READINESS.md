# KAPAY Revenue OS — global compliance-by-design baseline

**Status:** architecture and product controls; not legal certification  
**Prepared:** 2026-12-07  
**Applies to:** product architecture, SaaS workspaces, CRM, analytics, affiliate tracking, marketing automation, AI features and future billing  
**Geography:** jurisdiction-neutral core; configurable market profiles. Do not infer the project's legal home or deployment region from user geolocation.

> This document is an engineering/product baseline, not legal advice. Applicability depends on the actual legal entities, establishment, target markets, users, data flows, business model and current law. Before commercial launch in a market, obtain qualified local review and verify current regulator guidance.

## 1. Architecture decision

KAPAY will use a **global core + explicit jurisdiction profiles** model.

- The core implements a conservative baseline: purpose limitation, data minimisation, security, accountability, least privilege, auditable consent/preferences, deletion/export workflows and privacy-safe defaults.
- A workspace owner explicitly selects the markets in which the workspace offers services or runs campaigns. A market profile is a configuration input, not a declaration that the platform itself is established there.
- The system must not use IP geolocation as the sole method to decide legal applicability, consent, data residency or user rights. Geolocation may be a separately disclosed, minimised signal where there is a documented lawful purpose.
- If a relevant market profile is missing, ambiguous or stale, the product fails closed for the affected activity: pause non-essential tracking, marketing sends, cross-border transfers or regulated financial actions rather than silently assuming permission.
- Jurisdiction profiles can tighten controls; they cannot weaken the global security baseline.

## 2. Cross-jurisdiction legal signals to model

This is a selected engineering map, not an exhaustive list of countries or sector laws.

| Market / regime | Product implications to model | Primary reference |
|---|---|---|
| EU/EEA — GDPR | Lawfulness, fairness and transparency; purpose limitation; minimisation; accuracy; storage limitation; integrity/confidentiality; accountability. Rights handling, processor contracts, records, security and transfer safeguards need operational workflows. | European Commission GDPR principles and international transfer guidance: https://commission.europa.eu/law/law-topic/data-protection/information-business-and-organisations/principles-gdpr_en and https://commission.europa.eu/law/law-topic/data-protection/international-dimension-data-protection/rules-international-data-transfers_en |
| EU/EEA — international transfers | Do not assume that hosting outside the EEA is automatically prohibited or automatically permitted. Track transfer destination, parties, role, adequacy or another valid mechanism, and any required assessment/supplementary safeguards. EU SCC modules must match the parties' actual roles and transfer. | https://commission.europa.eu/law/law-topic/data-protection/international-dimension-data-protection/standard-contractual-clauses-scc_en |
| UK — UK GDPR / PECR | Separate privacy-law basis from device-storage/access rules. Non-essential cookies and similar technologies generally require clear information and active consent; direct marketing rules vary by channel and recipient type. Maintain consent state and suppression lists. | ICO cookies guidance: https://ico.org.uk/for-organisations/direct-marketing-and-privacy-and-electronic-communications/guide-to-pecr/cookies-and-similar-technologies/ ; electronic marketing: https://ico.org.uk/for-organisations/direct-marketing-and-privacy-and-electronic-communications/guide-to-pecr/electronic-and-telephone-marketing/ |
| California — CCPA as amended by CPRA | Support notice, access/know, deletion, correction, opt-out of sale/sharing where applicable, non-discrimination and Global Privacy Control handling where legally required. Applicability thresholds and exemptions must be checked, not assumed. | California DOJ overview: https://oag.ca.gov/privacy/ccpa |
| United States — CAN-SPAM | Commercial email workflow must support accurate sender/subject, advertising identification where required, valid postal address, working opt-out and suppression handling. CAN-SPAM is not a substitute for stricter state, sector or other-country rules. | FTC compliance guide: https://www.ftc.gov/business-guidance/resources/can-spam-act-compliance-guide-business |
| Canada — CASL | Commercial electronic messages generally require a valid consent basis, sender identification/contact information and a working unsubscribe mechanism. Store evidence and source/time/scope of consent; withdrawals must propagate to sending systems. | CRTC requirements: https://crtc.gc.ca/eng/internet/anti/reg.htm |
| Brazil — LGPD | Track lawful basis, purpose, data-subject rights, security and international-transfer mechanism. ANPD's international transfer regulation recognises adequacy and contractual mechanisms including standard contractual clauses; assess the actual transfer before enabling it. | ANPD Resolution CD/ANPD 19/2024: https://www.gov.br/anpd/pt-br/acesso-a-informacao/institucional/atos-normativos/regulamentacoes_anpd/resolucao-cd-anpd-no-19-de-23-de-agosto-de-2024 |
| India — DPDP Act 2023 / Rules 2025 | Treat commencement as phased, not as one blanket effective date. Build notice, consent/legitimate permitted-use mapping, security, rights/grievance and retention/deletion capabilities, and maintain a reviewed implementation calendar for each provision. | MeitY DPDP Rules 2025 and commencement provisions: https://www.meity.gov.in/static/uploads/2025/11/53450e6e5dc0bfa85ebd78686cadad39.pdf |

Additional regimes (for example, PIPEDA/provincial laws, state privacy laws, APPI, PIPL, POPIA, sector-specific health/financial rules, children's privacy, telecom and consumer-protection laws) must be added when the relevant market, data or product feature is in scope.

## 3. Product-level compliance controls

### 3.1 Workspace governance and data roles

- Each workspace records its legal/business identity, declared operating markets, controller/business role where applicable, privacy contact, and the configured retention policy.
- The SaaS operator's processor/service-provider role and any independent-controller activities must be documented per data flow; do not assume one role applies to every feature.
- Maintain a subprocessor register: provider, purpose, data categories, processing locations, transfer mechanism, contract/DPA status, and last review date.
- Keep workspace membership, access, export, deletion, consent changes and administrative actions in an append-only audit trail. Redact secrets and unnecessary personal data from audit payloads.
- Do not use user-editable profile metadata as an authorization source. Database membership and role checks remain authoritative.

### 3.2 Consent and preference ledger

Represent each preference as a versioned event, not a single mutable boolean:

- subject/workspace reference;
- purpose and channel (analytics, attribution, email, SMS, push, cookies/device storage, profiling, AI-assisted processing);
- legal basis or consent type as configured by the responsible controller;
- notice/policy version and language;
- action (granted, denied, withdrawn, expired, overridden by legal requirement);
- timestamp, collection method, source and evidence reference;
- market profile and applicable policy version.

Requirements:
- No pre-ticked or bundled optional consent.
- Withdrawal must be as easy as granting and must propagate to connected providers.
- Consent for cookies/device storage is separate from the lawful basis for later processing.
- Service/transactional messages and marketing messages must be classified separately.
- Suppression is durable: an unsubscribe must not be undone by importing a contact list.
- Do not send a campaign if required evidence is absent or the market/channel rule is unresolved.

### 3.3 Privacy-safe analytics and affiliate tracking

- Do not store raw IP addresses by default. If temporarily required for security/abuse controls, document purpose, access, transformation and short retention; keep it separate from marketing profiles.
- Do not use browser fingerprinting or covert cross-site identifiers.
- Avoid collecting full referrer URLs, query strings, precise location, device fingerprints or user-agent detail unless specifically necessary and justified.
- Never place email, phone, account IDs or other direct identifiers in UTM parameters or public tracking URLs.
- Use opaque, random click references; keep the mapping server-side and access-controlled.
- Configure retention per event class (raw clicks, conversion payloads, attribution aggregates, security logs); aggregate or delete raw events when their purpose expires.
- Provide consent-aware tags/SDK activation. Essential security/session processing is not a blanket exemption for advertising or behavioural analytics.
- Do not let attribution create commissions, payable balances or payouts. Keep click/conversion intake separate from finance ledger approval.

### 3.4 Data subject and customer rights operations

Provide a verified, auditable workflow for:
- access/export;
- correction;
- deletion/erasure, including downstream processors where applicable;
- restriction/objection/opt-out where applicable;
- consent withdrawal;
- complaint/escalation;
- account closure and workspace ownership transfer.

The workflow must identify data by verified subject/workspace mapping, preserve legally required records where an exception applies, and explain any retained categories and reasons. Do not promise immediate physical deletion from backups; define backup expiry and restoration safeguards.

### 3.5 Security and incident readiness

- Tenant isolation is a release blocker: workspace membership, operation-level RLS, tenant-safe relationships and negative cross-tenant tests.
- No service-role or privileged secret in browser bundles, Git, client-side environment variables or logs.
- Encrypt transport; rely on managed encryption at rest where provided and document provider boundaries.
- Enforce MFA for privileged operators where supported, least-privilege service tokens, rotation, secret inventory and access review.
- Log security events without logging passwords, tokens, raw payment credentials or unnecessary personal data.
- Maintain incident triage, evidence preservation, affected-workspace identification, processor escalation, regulator/customer notification decision tree and a tested recovery plan.
- Define breach-notification clocks per applicable law and contract; never hardcode one universal deadline.

### 3.6 Marketing, affiliate and AI safeguards

- Every campaign must identify the advertiser/sender, audience source, market, channel, consent/lawful-basis evidence, suppression check and unsubscribe destination.
- Affiliate content must disclose material relationships clearly and near the recommendation, and must not make unsupported earnings/performance claims.
- Do not scrape restricted sources, bypass access controls, harvest contact details or automate unsolicited mass outreach.
- AI features must disclose material AI use where required, minimise prompts, avoid sending sensitive/customer data to providers without an approved data-processing basis, and allow human review for consequential actions.
- Do not infer sensitive traits or build targeting segments based on protected/sensitive characteristics.
- Add market-specific review for children, health, financial, political or other sensitive advertising before enabling those verticals.

### 3.7 Financial and payout boundary

KAPAY remains a business workflow and analytics platform by default, not a bank, wallet, escrow provider, money transmitter or payment institution.

- Do not custody customer funds or execute transfers in the base product.
- Separate commission calculation, approval, reconciliation, tax documentation and payout execution.
- Before enabling any money movement, assess licensing/registration, KYC/AML, sanctions screening, consumer protection, safeguarding, tax, chargebacks and provider contracts for each relevant country and role.
- Use a regulated payment provider for payment execution where appropriate; the provider's availability does not by itself resolve KAPAY's legal obligations.
- Keep payout execution disabled until the business model and jurisdictions receive specialist review and explicit product-owner approval.

## 4. Jurisdiction profile contract (future configuration)

A market profile should be versioned and contain at least:

```ts
type MarketProfile = {
  marketCode: string;                 // explicit product market, not inferred IP country
  policyVersion: string;
  effectiveFrom: string;
  reviewedAt: string;
  reviewedBy: string;
  privacyRegimes: string[];
  cookieMode: "opt_in" | "limited_exemption" | "disabled";
  marketingRules: {
    email: "opt_in" | "consent_or_exception" | "opt_out";
    sms: "opt_in" | "disabled" | "review_required";
    push: "opt_in" | "disabled" | "review_required";
  };
  transferMechanisms: string[];       // approved per transfer and role, not generic toggles
  retentionPolicyId: string;
  rightsWorkflowId: string;
  financialFeatures: "disabled" | "review_required" | "approved";
  status: "draft" | "reviewed" | "active" | "suspended";
};
```

This is a design contract only. Do not create a live table or enable a profile until the schema inventory and authorization design are complete. A profile marked `active` must have a named reviewer and source links. Keep historical versions for audit.

## 5. Release gates

A feature is not globally enabled merely because it builds. Each feature/market pair must pass the applicable gates:

1. **Data map:** fields, purpose, subjects, recipients, storage region, transfers and retention documented.
2. **Role map:** controller/processor/service-provider roles and contracts identified.
3. **Legal basis:** purpose-specific basis and any consent requirements reviewed.
4. **UX:** notices, choices, withdrawal and rights paths are implemented and testable.
5. **Security:** tenant isolation, RLS, secrets, abuse prevention and audit checks pass.
6. **Retention:** automated deletion/aggregation and backup expiry are defined.
7. **Vendor:** DPA/subprocessor and transfer mechanism reviewed.
8. **Marketing:** sender identity, consent evidence, suppression and unsubscribe work end-to-end.
9. **Finance:** regulated activity assessment complete; money movement remains off until approved.
10. **Evidence:** tests, reviewer, policy version and approval are stored in the release record.

## 6. Implementation sequence for KAPAY

### G0 — inventory and data-flow map (next technical task)
- Inventory tables, columns, relationships, RLS, triggers, views, RPCs, Edge Functions, Cloudflare resources and current external providers.
- Classify fields as public, business-confidential, personal, sensitive, financial or security metadata.
- Map each data flow to purpose, controller/processor role, recipient, region and retention.
- Reconcile this with tenant/workspace T0. No schema mutation until the live Supabase inventory is reachable and saved.

### G1 — privacy and consent primitives
- Implement a consent/preference event model and suppression ledger in a non-production branch.
- Define typed purpose/channel values, immutable events, policy versioning and verified subject mapping.
- Add tests for withdrawal, replay, import suppression and workspace isolation.

### G2 — privacy-safe tracking intake
- Implement a Cloudflare Worker scaffold with fail-closed configuration, opaque click IDs, link lookup, URL allowlisting, request-size limits, rate limiting and idempotency.
- Keep raw IP and unnecessary headers out of persisted analytics.
- Add Turnstile or equivalent only after server-side verification is configured.
- Conversion adapters verify provider signatures and replay protection; no automatic commission/payout writes.

### G3 — rights, retention and audit workflows
- Build export/delete/correction request lifecycle, retention jobs and append-only audit events.
- Test backups/restores and downstream processor propagation.

### G4 — market activation
- Add a reviewed market-profile registry and feature gates.
- Activate one market/channel at a time after qualified legal review; maintain a dated compliance evidence record.

### G5 — finance and advanced automation
- Keep payment execution, regulated data categories, sensitive targeting and autonomous mass outreach disabled until separate approval.

## 7. Current project boundary

- The current tenant/workspace design remains a blueprint; the live Supabase connection previously returned `ECONNREFUSED`. Refresh T0 before any schema changes.
- The shared demo snapshot migration remains unapplied.
- No public tracking endpoint, marketing send, payout, payment or Production deployment is authorised by this document.
- Work in isolated Git branches and pull requests. Merge and Production rollout require explicit approval.

## 8. Review cadence

- Review jurisdiction source links and effective dates at least quarterly and before entering a new market.
- Re-review after material changes to targeting, cookies, analytics, AI vendors, payment flows, data location or subprocessors.
- Treat regulator guidance as changeable; pin the legal text and effective date used for each approval.
