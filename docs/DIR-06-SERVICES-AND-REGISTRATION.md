# DIR-06 — Services, registrations and launch resources

## 1. Existing KAPAY infrastructure — already connected

| Service | Purpose | Current state |
|---|---|---|
| KAPAY Revenue OS | Affiliate operations workspace | Production: https://kapay-revenue-os.pages.dev |
| GitHub | Source control and CI | Connected; DIR-06 tracking changes are in draft PR #3 |
| Cloudflare Pages | Hosting | Connected to the deployment repository |
| Supabase | Database, Auth, Edge Functions | Connected; 12 affiliate tables, RLS enabled |
| Supabase Edge Function affiliate-click | Click logging and redirect | Deployed ACTIVE; no live tracking links enabled yet |

Do not create duplicate projects or accounts for these services.

## 2. Priority partner networks — create publisher/partner accounts

### Priority 1 — PartnerStack
- Registration: https://partnerstack.com/partners-and-publishers
- Official onboarding guide: https://support.partnerstack.com/hc/en-us/articles/20574018677395-Joining-the-PartnerStack-Network
- Create a partner account, complete the Network Profile, submit the Network application, then apply to individual SaaS programs.
- Prepare: legal/display name, business website, LinkedIn profile (if available), country of residence/tax residence, audience countries, promotion channels, audience size, customer profile, business description.
- The network approval is separate from each advertiser's approval.
- Payouts: the official guide lists PayPal, Stripe and Airwallex direct deposit. The published Airwallex bank-country list does **not** include Russia; do not treat an Indonesian bank route as available just because the operator may be physically outside Russia. PayPal/Stripe eligibility for this specific Russian tax-resident profile remains unverified. Check the actual account's payout options and bank-account country before applying or promoting. Official guide: https://support.partnerstack.com/hc/en-us/articles/360009377934-Configuring-payout-providers
- The network onboarding guide says partners are welcome from all locations, but that is not a guarantee that a supported payout route exists for every tax/bank profile. Network approval and payout eligibility are separate gates.

### Priority 2 — Awin
- Publisher registration: https://ui.awin.com/publisher-signup/en/awin/
- Official registration guide: https://success.awin.com/s/article/How-do-I-join-Awin-as-a-Publisher?language=en_US
- Requirements: age 18+, an owned promotional asset (website, blog, social channel or newsletter), accurate description of how traffic is generated; tax and bank details are required for payouts.
- Choose the primary market based on where most audience and sales originate, not simply the country where the operator is physically located.
- Payment guide: https://success.awin.com/articles/en_US/Knowledge/what-are-the-available-payment-methods
- For publishers outside the main currency region, international payment methods may be offered. Russia-specific bank and payout eligibility is unverified; confirm directly in the publisher account before promoting.
- Awin's public help pages have differed on the signup deposit/fee; verify the amount shown in the live signup flow before paying.

### Priority 3 — impact.com
- Partner registration: https://app.impact.com/signup/none/create-new-mediapartner-account-flow.ihtml?execution=e3s1#/?viewkey=signUpStart
- Official getting-started guide: https://impact.com/downloads/ebooks/getting-started-on-impact-com-ebook-0722.pdf
- Select the media partner/publisher model, provide accurate business and contact details, add the website/social/email promotional properties, complete phone verification, then apply to brands in the marketplace.
- Review payout methods, tax interview, country support and thresholds in the account before choosing campaigns.

### Later options — only after first traffic proof
- CJ Affiliate publisher registration: https://signup.cj.com/member/signup/publisher/#/
- Rakuten Advertising: https://pubhelp.rakutenadvertising.com/
- Do not open every network at once; first complete PartnerStack and one backup network.

## 3. Priority direct programs to apply for after network approval

Use the official partner pages below; terms, geography and acceptance can change. Save the date and source URL in DIR-06 and do not activate an offer until approval and a personal tracking link are issued.

- HubSpot: https://www.hubspot.com/partners/affiliates
- Make: https://www.make.com/en/affiliate
- Pipedrive: https://www.pipedrive.com/en/affiliate
- ElevenLabs: https://elevenlabs.io/affiliates
- beehiiv: https://www.beehiiv.com/partner-program

## 4. Traffic and measurement services

### Google Search Console — required, free
- Start: https://search.google.com/search-console
- Add URL-prefix property: https://kapay-revenue-os.pages.dev/
- Verify with the HTML meta-tag method. Add the exact verification tag to the public site's <head>, publish, then click Verify.
- When a custom domain is connected later, add a Domain property and verify through DNS in Cloudflare.
- Official guide: https://support.google.com/webmasters/answer/34592?hl=en

### Google Analytics 4 — required, free
- Start: https://analytics.google.com/
- Create a property named KAPAY Affiliate.
- Reporting time zone: choose the operator's business reporting timezone; keep it consistent with the CRM.
- Create a Web data stream for https://kapay-revenue-os.pages.dev/.
- Copy the Measurement ID (G-...) and keep it private to the configuration workflow; it is not a password.
- Install the Google tag once, after confirming privacy/cookie disclosure requirements.
- Official guide: https://support.google.com/analytics/answer/14183469

### Google Tag Manager — optional
- Start: https://tagmanager.google.com/
- Use only if multiple tags/events need central management. For the first MVP, direct GA4 installation is simpler.
- Do not install both direct Google tag and duplicate GTM tags for the same stream.

### Bing Webmaster Tools — optional, free
- Start: https://www.bing.com/webmasters/
- Import the verified Search Console property where available, or verify the site separately.


## 5A. Per-entity application profile (implemented in DIR-06 branch)
Each network application and each direct-program application carries its own independent Network Profile data. Fields: business/display name; business website; LinkedIn URL; business/operator location country; legal-entity registration country; business description; business/partner type; industries; promotion channels and URLs; customer types; preferred commission model; tax-residence country; audience countries and shares; monthly audience size and metric; audience evidence URL; monthly website sessions; GA4 evidence/period; verification date. Russia (RU) is saved only as the owner-confirmed tax-residence value. Other fields remain blank until evidence/owner confirmation. No audience number or physical/business location is inferred.

## 6. Notifications and automation

### Telegram Bot — recommended, free
- Create a bot with the official BotFather: https://t.me/BotFather
- Create a private operator chat and obtain its chat ID.
- Store the bot token only in Supabase Function Secrets (never in GitHub, browser code or this document).
- Planned alerts: new conversions, rejected/approved commissions, payout due, tracking endpoint errors, weekly revenue report.

### Automation runtime — defer until workflows are defined
- Existing GitHub Actions can run repository checks.
- Supabase Edge Functions handle event/webhook logic.
- n8n can be added later if a persistent automation host is available. Do not assume n8n Cloud or a free always-on server is available.
- Google Sheets may be used for exports and manual reconciliation, not as the source of truth.

## 7. Legal and payout readiness

Before publishing affiliate content or receiving commissions:
1. Confirm the operator's legal name, tax residence and individual/company status.
2. Publish a privacy policy explaining analytics, tracking, data purposes, retention and contact details.
3. Publish a clear affiliate disclosure on relevant pages and near affiliate links.
4. Check each program's traffic restrictions (paid search, brand bidding, email, incentives, social, coupon, trademark and geographic rules).
5. Confirm the payout method can receive funds in the operator's actual country and legal name.
6. Confirm tax forms and local tax obligations with a qualified local adviser.
7. Do not send personal identity documents, bank statements or tax numbers through ChatGPT or GitHub.

## 7. What to enter in DIR-06

For each network/program:
- Network/advertiser name and official website
- Application status and date
- Approved country/geographies
- Commission model and amount
- Cookie/attribution window
- Payout method, currency, threshold and schedule
- Traffic restrictions
- Personal affiliate URL
- Supported click-ID/sub-ID parameter (if documented)
- Postback/webhook documentation URL
- Date last verified and evidence notes

For each tracking link:
- Use a unique tracking_id of at least 8 characters (letters, numbers, underscore or hyphen).
- Paste the exact affiliate URL issued by the network into destination_url.
- Set click_id_parameter only when the advertiser/network explicitly documents the parameter name (e.g. sub-ID parameter). Do not guess it.
- Keep status = draft until the network link and destination have been verified.
- Activate only after a test click is confirmed.

## 8. Activation gates

A campaign is not ready to launch until all are true:
- The publisher account is approved.
- The specific advertiser program is approved.
- The affiliate URL is issued and tested.
- The destination is HTTPS and belongs to the expected advertiser.
- The network's click-ID parameter is confirmed or the campaign is explicitly marked as click-only reporting.
- Privacy and affiliate disclosures are published.
- Analytics and click tracking are tested.
- Paid media has an explicit budget approval.

## 9. Current engineering status

- Database: affiliate entities and RLS already exist.
- Click endpoint: deployed as Supabase Edge Function affiliate-click, version 1.
- Database field click_id_parameter: added.
- Click tracking UI change: in draft GitHub PR #3; not in production.
- Function runtime test: pending because this environment could not reach the public Supabase function URL. Do not activate real links until browser-level test confirms insert + redirect.
- Conversion postback: not implemented yet; build after the first approved network identifies its exact postback format and sub-ID rules.

## 10. Conversion postback endpoint (engineering ready; secret setup required)

- Endpoint: `https://oliyosohbvroweyywzhf.supabase.co/functions/v1/affiliate-postback`
- Function is deployed and ACTIVE. It accepts GET postbacks with these parameters:
  - `token`: shared secret (or Authorization: Bearer header when the network supports headers)
  - `source`: stable network/program identifier (2–80 letters/numbers/underscore/dot/hyphen)
  - `click_ref`: the internal click ID appended by the KAPAY tracking redirect
  - `conversion_id`: the partner network's unique conversion/order ID
  - optional `type`: lead, sale, trial, subscription, other
  - optional `status`: pending, approved, rejected, refunded
  - optional `amount` + `currency`: order value, not commission
  - optional `commission` + `commission_currency`: partner commission value
  - optional `occurred_at`: ISO timestamp
- Example template (replace values with real network macros only after checking that network's docs):
  `https://oliyosohbvroweyywzhf.supabase.co/functions/v1/affiliate-postback?token=YOUR_SECRET&source=network-code&click_ref={subid}&conversion_id={transaction_id}&amount={sale_amount}&currency={currency}&commission={commission}&commission_currency={currency}&status=pending`
- Do not paste the secret in GitHub, the browser, public documents, or ChatGPT. Configure `AFFILIATE_POSTBACK_TOKEN` in Supabase Edge Function Secrets: https://supabase.com/dashboard/project/oliyosohbvroweyywzhf/functions/secrets
- Generate a long random value (at least 32 bytes), store it once, then copy the exact value into the partner network's postback template. Never use the literal placeholder above.
- This is a generic adapter, not a verified native integration for every network. Before activation, map the network's documented macros to the parameters above and run a controlled test conversion.
- Duplicate protection is enforced by unique (source, external_conversion_id) conversion identity and one commission record per conversion. Repeat postbacks update the existing conversion and commission status (for example pending → approved/rejected/refunded) instead of creating duplicates.
- Until the secret is configured, requests return 401/503 and no real conversion can be accepted.


## 11. Registration workbook and Google Sheets integration status

- Workbook template: `docs/DIR-06-PARTNER-REGISTRATION-REGISTRY.xlsx` is maintained as a separate deliverable outside this repository; the downloadable XLSX contains tabs «Регистрации», «Программы», «Интеграции», «Контроль запуска».
- Current CRM inventory: 30 program candidates are present in `affiliate_programs`; all remain in `research` status. This is a research backlog, not evidence of applications or approvals.
- The Google Drive connector lookup returned `DISABLED_BY_ADMIN` / `NOT_AVAILABLE`. No Google spreadsheet was created or edited. To initialize a user-owned spreadsheet after access is enabled, use `docs/DIR-06-GOOGLE-SHEETS-SETUP.gs` from Extensions → Apps Script and run `setupKapayDir06()`.
- Keep Supabase as the source of truth; Google Sheets is an operational view. Do not store passwords, OTPs, API secrets, tax IDs, bank details, identity documents or unrestricted personal affiliate URLs in a broadly shared sheet.
- Master operating prompt: `docs/DIR-06-MASTER-PROMPT.md`.


## 12. Unified cloud registration registry — Supabase

The canonical registration pipeline is stored in `public.affiliate_applications` in the existing KAPAY Supabase project. Do not create a second spreadsheet/database as the source of truth.

Each row represents one network registration or one advertiser-program application. Exactly one of `network_id` or `program_id` must be set. The registry stores status, signup URL, account email (optional; only after owner confirms the account), dashboard URL, application ID, submitted/decision/check dates, next action, next-action owner, next-check date, decision reason and evidence URL.

Statuses: `not_started` → `draft` → `owner_action_required` → `submitted` → `under_review` → `approved` / `rejected` / `changes_required` → `active` / `paused`.

RLS is enabled. Authenticated users need direction access to read and direction edit permission to create/update/delete. Anonymous access is revoked. Do not store passwords, OTPs, recovery codes, API secrets, tax IDs, bank details or identity documents. Personal affiliate URLs belong only in the protected offer/tracking workflow, not in broad exports.

Initial owner-action queue seeded with status `not_started`: PartnerStack (priority 1), Awin (priority 2 backup), impact.com (priority 3/defer). This records planned registrations only; no applications have been submitted and no accounts have been created by this process.

Supabase table is the canonical registry. XLSX/CSV exports are snapshots only. Google Drive connector is still blocked by admin, so no Google Sheet is claimed to exist. If an approved spreadsheet connector becomes available later, expose a read-only operational view from Supabase rather than maintaining duplicate records.


## 13. First-pass official program verification — 2026-12-06

The following five candidate records were refreshed in `public.affiliate_programs`. Their status remains `research`; none is approved or active for KAPAY.

| Program | Public commission evidence | Attribution / payout evidence | Key restriction / unresolved item |
|---|---|---|---|
| HubSpot | 30% recurring up to 1 year | 180-day cookie on official overview; application routes to Impact | Exact payout, country and tax eligibility require dashboard/terms review. Official: https://www.hubspot.com/partners/affiliates |
| Pipedrive | 20% year-one revenue share; 30% tier after sustained 2–5 sales/month; custom at 6+ | 90-day cookie; commission lock and monthly payout schedule described on official page; PartnerStack dashboard | Confirm actual payout rail/country availability and program approval. Official: https://www.pipedrive.com/en/affiliate-partnership |
| Make | 35% subscription commission for 12 months | 30-day cookie; payout requires USD 100 and 3 unique paying users; Wise only | Check Wise availability for the payout account country; Make trademark prohibited in ads without written consent; no commission on extra operations. Official: https://www.make.com/affiliate and https://help.make.com/affiliate-program |
| ElevenLabs | 22% on Starter/Creator/Pro/Scale; 11% on Business; first 12 months | Paid at end of third month following earning | Natural persons only, 18+, active account; no bot/script/automated registration, no self-referral; no enterprise commission. Official: https://elevenlabs.io/affiliates-terms |
| beehiiv | Current public page: up to 60% recurring for one year; exact tier rate varies | Official help says monthly payouts via Dub and tax forms through Stripe Express; 60-day cookie is documented in a May 2026 help article | Public pages differ on payout wording; latest Help Center materials describe Dub, while a public landing page still mentions PayPal. Verify live dashboard terms and country payout route before applying. Google/Bing search ads prohibited; no self-referral. Official: https://www.beehiiv.com/partners and https://www.beehiiv.com/support/article/13091611134103-how-to-join-the-partner-program-and-get-your-partner-link |

No offer received a final 100-point score in this pass: country eligibility, audience geography, exact payout route, full traffic restrictions and some attribution details remain incomplete. Numeric scores and a top-five final recommendation must wait for those checks.

## 14. Owner input required before PartnerStack application

The PartnerStack Network Profile asks for a functioning business website, location, business description, partner type, industries, sales channels, audience countries, customer types, monthly audience/traffic size and preferred commission structure. Typical review is stated as up to 5 business days, not guaranteed. Official onboarding: https://support.partnerstack.com/hc/en-us/articles/20574018677395-Joining-the-PartnerStack-Network

Do not infer tax residence from current physical location. Do not submit until the owner confirms the required profile facts and personally reviews the application.


## 8. Integration architecture — free-first

| Layer | Integration | Role | Status / gate |
|---|---|---|---|
| Source of truth | Supabase | CRM, applications, campaign, click, conversion, commission and payout data | Connected; keep canonical |
| Source control / deploy | GitHub + Cloudflare Pages | Branch reviews, CI, hosting | Connected; DIR-06 stays in Draft PR until tests pass |
| Search acquisition | Google Search Console + OpenSEO | Search queries, impressions, ranking and content research | OpenSEO connected; GSC account/property not yet confirmed |
| Web analytics | GA4 | Sessions, traffic geography, conversions and monthly audience evidence | Setup required; no traffic claims until data exists |
| Tag/event management | Google Tag Manager | Optional central tag management when multiple tools/events are needed | Defer; avoid duplicate GA4 tags |
| Alerts | Telegram Bot via Supabase Edge Functions | New conversion, commission status, payout reminders, webhook failures, weekly summary | Planned; bot token/chat ID not configured |
| Conversion attribution | affiliate-click + affiliate-postback | Redirect, click_ref, conversion and commission reconciliation | Functions deployed; secret, network macro mapping and E2E tests are blockers |
| Automation | Supabase Edge Functions + GitHub Actions | Event workflows and code/test automation | Existing; n8n only if a genuinely free reliable runtime is verified |
| Reporting aggregation | Windsor.ai (optional) | Consolidate GA4, Search Console, ad/social sources when several active channels exist | Optional; connect only after checking plan/limits and granting minimum scopes |
| Documents | GitHub docs + Supabase registry | Versioned operating docs and live application register | Active; Google Drive connector blocked by admin, do not create duplicate sheet |
| Payments | Network payout dashboards + bank/provider rails | Reconcile payable, withdrawn and received amounts | Blocked until payout eligibility for Russia tax residence and actual bank country is confirmed |

Avoid parallel CRM/task/document systems unless a concrete bottleneck appears. Paid connectors, paid traffic, and any service with non-zero billing require owner approval.
