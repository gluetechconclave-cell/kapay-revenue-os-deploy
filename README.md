# KAPAY Revenue OS

Static Cloudflare Pages deployment for KAPAY Revenue OS.

## Deployment
- Provider: Cloudflare Pages (Git integration)
- Production branch: `main`
- Root directory: `/`
- Build command: none (static HTML)
- Output directory: `.`

## Backend
The browser application connects to the existing Supabase project using its public publishable key. Row-level security remains enforced by Supabase; never place a service-role key in frontend code.
