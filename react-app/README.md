# KAPAY Revenue OS — isolated React foundation

This is a separate React/Vite application for incremental migration. It does not replace the root `index.html` or `payments.html`.

## Requirements
- Node.js >= 22.12
- npm

## Local setup
```bash
npm ci
cp .env.example .env.local
npm run dev
```

Only the Supabase project URL and publishable key belong in browser environment variables. Never add a Supabase service-role or secret key here.

## Quality checks
```bash
npm run typecheck
npm run lint
npm run test:run
npm run build
npx playwright install chromium
npm run test:e2e
```

## Registration safety

Self-service account creation is disabled by default. Keep `VITE_ENABLE_SIGNUP=false` until the workspace identity migration and tenant RLS policies have been rehearsed in an isolated Supabase environment and approved for rollout. Do not enable public signup merely because Supabase Auth accepts registrations: every new account must receive a verified workspace and must not inherit broad legacy CRM/affiliate access.

## Migration safety
- The legacy application remains the production source of truth.
- React is not wired to Cloudflare Pages production.
- Supabase schema, RLS, Edge Functions and payment flows are not changed by this foundation.
- Do not add real financial data, secrets, or personal customer data to analytics or test fixtures.
