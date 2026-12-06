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
- Payouts: the official provider guide lists PayPal, Stripe and Airwallex direct deposit. Airwallex direct deposit includes Indonesia; confirm the exact available method and bank account in the signed-in dashboard before relying on it. Official guide: https://support.partnerstack.com/hc/en-us/articles/360009377934-Configuring-payout-providers

### Priority 2 — Awin
- Publisher registration: https://ui.awin.com/publisher-signup/en/awin/
- Official registration guide: https://success.awin.com/s/article/How-do-I-join-Awin-as-a-Publisher?language=en_US
- Requirements: age 18+, an owned promotional asset (website, blog, social channel or newsletter), accurate description of how traffic is generated; tax and bank details are required for payouts.
- Choose the primary market based on where most audience and sales originate, not simply the country where the operator is physically located.
- Payment guide: https://success.awin.com/articles/en_US/Knowledge/what-are-the-available-payment-methods
- For publishers outside the main currency region, Payoneer may be used for international payments. Confirm the Indonesia/IDR route and fees in the account before promoting.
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

## 5. Notifications and automation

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

## 6. Legal and payout readiness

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
