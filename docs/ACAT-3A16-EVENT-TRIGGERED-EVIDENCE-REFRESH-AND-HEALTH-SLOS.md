# ACAT 3A.16 — Event-Triggered Evidence Refresh & Health SLOs

**Status:** offline implementation candidate; exact-head CI pending  
**Date:** 2026-12-14  
**Parent:** ACAT Evolution Core / 3A.15

## Purpose

Move from manual inventory toward event-aware evidence freshness without creating a second integration platform. Existing GitHub, Cloudflare and Supabase remain systems of record. This stage delivers an offline evaluator and activation-ready contract, not a live webhook receiver, scheduler or event bus.

## Architecture

1. Existing GitHub PR/workflow and Cloudflare Pages deployment events are candidate refresh hints.
2. Provider-specific events are normalized into stable event identity, provider, observation time, source status, latency and bounded retry metadata.
3. A trigger requests a read-only re-observation. Event receipt is not proof of health. Missing, partial, unauthorized, stale or contradictory evidence remains UNKNOWN/DEGRADED.
4. Health evaluation compares evidence age and latency against conservative provider objectives.
5. Transient failures may retry within a finite budget. Exhausted attempts go to dead-letter review. No automatic reconnect, failover, credential rotation, scope expansion or paid fallback.
6. Supabase remains read-only while migration provenance and CRM authorization blockers remain open.

## Initial engineering objectives (not measured SLAs)

| Provider | Freshness | Observation latency | Retry budget |
|---|---:|---:|---:|
| GitHub | 15 min | 5 s | 3 |
| Cloudflare | 15 min | 5 s | 3 |
| Supabase | 30 min | 8 s | 2 |

Collect evidence age, freshness attainment, latency distribution, unavailable/unauthorized/partial coverage, retry consumption, dead-letter count, schema drift and event-to-refresh delay. Do not claim p95 or uptime until a representative sample window exists.

## Offline implementation

- scripts/acat-event-health.rb — deterministic JSON evaluator, Ruby standard library only.
- tests/acat-event-health-test.rb — synthetic tests for healthy/stale/degraded, retry budgets, duplicate IDs, future timestamps, unsupported providers and deterministic digest.
- docs/schemas/acat-event-health-report.schema.json — strict report contract.
- docs/ACAT-3A16-REGISTRY-EXTENSION.yaml — stage overlay pending safe consolidation into canonical registry.

The evaluator makes no network calls, reads no credentials, invokes no provider and cannot mutate production. Output explicitly records these prohibitions.

## Q-Branch lab

Compare Lean (manual refresh), Resilient (event hint plus bounded retry) and Scale (batched/coalesced hints) against identical synthetic fixtures. Score correctness, freshness, latency, quota use, complexity and blast radius. Keep branches isolated; adopt only reviewed candidates with exact-head CI. No model cloning, credential copying or production authority replication.

## Assistant collaboration contract

The assistant is the integration intelligence and engineering copilot: capability planning, authorized provider/tool selection, API-contract research, evidence normalization, freshness/drift analysis, test generation, branch/PR preparation and exact-head CI review. It is not an autonomous owner of external accounts.

“Self-improvement” means measurable refinement of adapters, prompts, routing policies, tests and documentation. “Quantum replication” means parallel isolated Q-Branches evaluated against identical fixtures. It does not imply consciousness, independent desires, base-model self-modification or copying the model.

## Integration planes

- Control plane: assistant, authorized connectors, evidence adapters and policy planner.
- Runtime plane: existing Pages, Workers, Edge Functions and application services.
- Data plane: existing Supabase source of truth; no duplicate CRM/database.
- Governance plane: owner approvals, scopes, cost limits, audit and release gates.
- Satellites: Exa/TinyFish research; n8n, Apps Script, Telegram, Google Workspace and AI providers remain candidates until live authorization and health are evidenced.

Connect capabilities, not credentials. Keep control, runtime, data and governance separate.

## Current blockers and release gates

Read-only checks on 2026-12-14 reconfirmed Supabase ACTIVE_HEALTHY / PostgreSQL 17.12.0.002. affiliate-click v1 and affiliate-postback v2 are active with verify_jwt=false; inventory is not approval to route traffic. CRM accounts/contacts SELECT policy mismatch, missing migration source files, failed development branch and affiliate ingress/postback contract gaps remain blockers.

PR #24 remains Draft and unmerged. Exact-head CI and preview are required before claiming this stage verified. No webhook, Cron, Worker binding/route, secret, OAuth, Supabase DDL/RLS/Auth, production deploy or paid action is activated in 3A.16.

**Decision:** implement event-health intelligence offline now; treat live event intake and scheduled refresh as a separately approved release step.
