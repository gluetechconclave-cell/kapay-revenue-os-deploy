# Lead capture and Telegram setup

Prepared in this branch:
- `lead-capture.html`: Russian public lead form with direction, contact fields, consent, honeypot and UTM/click-ID capture.
- `supabase/functions/lead-capture/index.ts`: server-side handler. Checks exact production origin, validates fields and consent, verifies Cloudflare Turnstile, inserts a CRM lead, and optionally sends a Telegram notification.
- Existing `leads.source` and `leads.notes` fields are reused; no database migration is required.

## Required before enabling
1. Create a Cloudflare Turnstile widget for `kapay-revenue-os.pages.dev`.
2. Replace `REPLACE_WITH_TURNSTILE_SITE_KEY` in `lead-capture.html` with the public site key.
3. Configure Supabase Edge Function secrets: `TURNSTILE_SECRET_KEY`, `SUPABASE_SECRET_KEY`, `SUPABASE_URL` (legacy `SUPABASE_SERVICE_ROLE_KEY` is also accepted).
4. For Telegram notifications, also configure `TELEGRAM_BOT_TOKEN` and `TELEGRAM_CHAT_ID`.
5. Deploy `lead-capture` with JWT verification disabled only after secrets are configured. The endpoint is public, but fails closed if secrets are missing and requires valid Turnstile verification.

## Tests before production
- Missing or invalid Turnstile token is rejected.
- Valid token creates exactly one lead.
- Source and UTM values appear in lead notes.
- Telegram notification works when configured.
- Service-role key is never present in HTML or repository.
- Requests from non-production origins are rejected.

## Limitations
Contact details are stored in lead notes in this first version to avoid changing the DB schema. Telegram is outbound notification only; incoming bot commands are not connected. Turnstile is the anti-bot gate; a persistent per-IP quota would require a dedicated rate-limit store and is not included.
