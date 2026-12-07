# DIR-06 — Integration architecture and automation map

Updated: 2026-12-06

## Principles

- Free-first; no new paid service or subscription without explicit owner approval.
- Supabase is the canonical source of operational records. Do not create parallel copies of the same business entities in Sheets/Airtable.
- GitHub is the source of application code and change history; Cloudflare Pages serves the application.
- Every external integration is opt-in and must have a named owner, purpose, data scope, credential location and health check.
- Credentials belong only in the provider's secret manager. Never put API keys, bot tokens, postback tokens or service-role keys in this repository, browser code, spreadsheets or chat.
- An external event may create a draft or task automatically; it must not submit partner applications, accept legal terms, spend money, publish content or request payouts without owner approval.

## Recommended stack

| Capability | Primary | Purpose | Current state |
|---|---|---|---|
| Operational database and auth | Supabase | Canonical records, RLS, Edge Functions | Existing project active |
| App hosting/CDN | Cloudflare Pages | Serve Revenue OS | Existing production deployment; this branch is not deployed |
| Source control and CI | GitHub | Versioning, review, function checks | Connected; PR #3 remains unmerged |
| Click tracking | Supabase Edge Function `affiliate-click` | Record click ID and redirect | Deployed; end-to-end runtime test still required |
| Conversion postback | Supabase Edge Function `affiliate-postback` | Receive network conversion events | Deployed; token secret and network-specific macros not configured |
| Web analytics | GA4 | Sessions, landing pages, outbound affiliate clicks | Recommended; no connection confirmed |
| Organic search | Google Search Console | Queries, pages, impressions, clicks | Recommended; no connection confirmed |
| Tag/event management | Google Tag Manager (optional) | Consistent GA4 event deployment | Optional; use only if direct GA4 tagging becomes hard to maintain |
| Owner notifications | Existing KAPAY Telegram notification adapter (reuse PR #2 implementation if/when merged and verified) | Alerts for approvals, postback errors, payout events and overdue tasks | Reuse before creating anything new; DIR-06 alerts are not connected yet |
| Lightweight scheduled jobs | Supabase scheduled functions where available; otherwise GitHub Actions for repository-only jobs | Daily reconciliation and health checks | Not configured; choose one scheduler, avoid duplicate runners |
| Content planning | Existing `affiliate_content` table | Editorial pipeline and disclosure checklist | Available in CRM |
| Partner network reporting | Native PartnerStack/Awin/impact exports or approved APIs | Reconcile clicks, conversions, commissions and payout statements | Network access not yet approved; adapter mapping pending |

## Entity lifecycle and automation contracts

1. **Research → network/program**
   - Save the official terms URL, source date, geography, payout method, cookie window, restrictions and evidence notes.
   - Keep unknown terms blank/unknown; do not infer eligibility or commission.
   - A program can become eligible for an application only after country, payout and traffic-method checks.

2. **Registration profile → application**
   - One `affiliate_applications` row represents one target: exactly one network OR one program.
   - Each application row carries its own profile fields: legal/business name, website, LinkedIn, operating location, entity registration country, tax-residence country, business description, partner type/industry, promotion channels, customer types, audience countries and monthly audience size.
   - Store audience metric, source URL, measurement period and verification date separately. Do not substitute estimated traffic for measured audience.
   - Current owner-confirmed tax residence: Russia. The form default is Russia; operator location and audience geography remain independent.
   - Agent may prepare a draft and checklist; owner submits, completes KYC, accepts terms and enters payout/tax details.

3. **Approval → offer → campaign**
   - On approval, prepare an offer draft from the verified program record and create a launch checklist.
   - Do not activate the offer until program approval, country eligibility, allowed traffic sources, disclosure requirements, payout setup and tracking method are confirmed.
   - A campaign references one approved offer and stores channel, UTM values, budget, dates and owner approval state.
   - Tracking links are generated only from the network's official URL format and supported click-ID macro.

4. **Click → conversion → commission**
   - Click endpoint creates a first-party click record and forwards only to the approved destination.
   - Postback adapter maps the network's documented macro names to canonical `source`, `click_ref`, `conversion_id`, status, amount and currency.
   - Enforce idempotency on external conversion IDs; preserve raw source identifiers for reconciliation.
   - Unknown source, missing token, duplicate conversion or invalid click reference must be rejected/logged safely; never fabricate a conversion.
   - Network-specific macro mapping is a separate adapter, not a guessed generic URL.

5. **Commission → payout → reconciliation**
   - Pending, approved, reversed and paid commissions remain distinct.
   - Payout rows are reconciled against provider statements and bank/provider settlement records.
   - Financial totals are grouped by currency; no implicit FX conversion.
   - ROI is shown only when actual investment is recorded in the same currency and period.

6. **Content → publication → analytics**
   - Content record references the offer and campaign, includes channel, intent, CTA, canonical URL and disclosure status.
   - Block publication readiness when required affiliate disclosure is not checked.
   - GA4 events should distinguish `affiliate_outbound_click`, `lead_submit`, and other meaningful conversions; avoid sending personal data.
   - Search Console and GA4 metrics are imported as analytics observations, not used to overwrite CRM facts.

## Minimal event/alert rules

| Event | Automatic action | Approval boundary |
|---|---|---|
| Application needs owner action | Create/refresh owner task and Telegram alert | Owner submits |
| Application approved | Prepare offer draft and setup checklist | Owner activates offer |
| Offer activated | Allow campaign draft creation | Owner approves spend and launch |
| Campaign activated | Create/validate UTM and tracking-link checklist | Network link/macro must be verified |
| Postback received | Deduplicate, store conversion, update commission state per mapping | Reversals/refunds follow source evidence |
| Postback failure | Log error, notify owner, keep campaign status unchanged | Owner/network support resolves |
| Commission approved | Update finance dashboard and payout forecast | Owner requests payout if required |
| Payout marked paid | Reconcile reference, amount, currency and date | Never mark paid from an unverified webhook |
| Content marked published | Queue analytics check and disclosure audit | Publication remains owner-controlled |
| Daily health check | Report stale applications, broken tracking, missing mappings, pending payouts | No automatic spending or external submission |

## Security, privacy and compliance gates

- Keep service-role keys and all integration secrets server-side in Supabase Secrets or the provider's secret manager.
- Use least-privilege tokens; rotate tokens after suspected exposure.
- Prefer authorization headers over query-string secrets where the network supports them; query strings may be captured in logs.
- Apply RLS to all user-facing records; verify role and direction access before enabling writes.
- Do not send email addresses, names, tax identifiers, payment details or other personal data to GA4, Telegram alerts or public logs.
- Add and review privacy notice, cookie/consent approach and affiliate disclosure before public traffic.
- Verify Russia tax-residence and payout eligibility with each network/provider directly; an available payment rail for another country is not proof of eligibility for this account.
- Run test click → redirect → postback → deduplication → commission → reconciliation before enabling live links.

## Implementation sequence

1. Finish DIR-06 dashboard UI and verify responsive behavior, filtering, edit/create flows and RLS.
2. Complete click endpoint runtime smoke test on a non-monetized test destination.
3. Configure `AFFILIATE_POSTBACK_TOKEN` in Supabase Secrets (owner action) and test a synthetic event.
4. Select the first approved network; map only its documented postback macros and test against its sandbox/test mode.
5. Connect GA4 and Search Console with read-only/reporting scope; define event naming and UTM conventions.
6. Add Telegram alerts through a server-side function and secret storage; do not put the bot token in frontend code.
7. Add a single daily reconciliation/health scheduler after event and retry semantics are tested.
8. Only then activate one organic campaign. Paid traffic requires separate explicit budget approval.

## Current known blockers

- No partner application has been submitted or approved.
- Russia payout/tax eligibility is not yet confirmed for each selected network.
- `AFFILIATE_POSTBACK_TOKEN` is not configured.
- Network-specific postback macros have not been verified.
- Click and postback end-to-end runtime tests have not been completed.
- GA4, Search Console and Telegram are not connected.
- Privacy/disclosure review is still required.
- The UI changes in this branch are not production-deployed; PR #3 is not merged.
