# ACAT 3A.75 Testnet Execution Contract Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox syntax for tracking.

**Goal:** Add a deterministic, provider-neutral testnet execution lifecycle contract and reconciliation evaluator without connecting to an exchange.

**Architecture:** A pure Ruby evaluator consumes an explicitly marked simulation request, validates policy and lifecycle events, then emits a deterministic reconciliation report. GitHub Actions runs focused tests and the existing paper/risk/live-gate regression suite.

**Tech Stack:** Ruby 3.3, Minitest, BigDecimal, JSON, SHA-256, GitHub Actions.

**Spec:** docs/superpowers/specs/2026-12-15-acat-3a75-testnet-execution-design.md

## Global Constraints

- Mode must be exactly testnet_simulation; never accept live.
- No network client, exchange SDK, credentials, signing or external order API.
- No transfers, withdrawals, database writes, new resources, paid services, merge or production deploy.
- Reuse existing GitHub Actions workflow, registry, ledger and risk authority.
- All authority flags for exchange access and Live execution remain false.

## Review Focus

- Decimal inputs supplied as floats or malformed strings must quarantine.
- Reused event ID or idempotency key with changed content must quarantine.
- Duplicate identical events must be ignored deterministically.
- Partial fills exceeding requested quantity or fee cap must quarantine.
- Invalid lifecycle transitions and sequence/time regressions must quarantine.

---

### Task 1: Execution contract evaluator

**Files:**
- Create: scripts/acat-testnet-execution-adapter.rb
- Test: tests/acat-testnet-execution-adapter-test.rb

**Interface:** ACAT::TestnetExecutionAdapter.run(input_hash) -> report_hash.

- [x] Define focused lifecycle, allowlist, notional, idempotency and reconciliation tests.
- [x] Validate Ruby syntax and focused tests on exact PR head.
- [x] Implement evaluator using BigDecimal and deterministic canonical digest.
- [x] Re-run focused tests and full regression suite.

### Task 2: Schema and CI

**Files:**
- Create: docs/schemas/acat-testnet-execution-report.schema.json
- Modify: .github/workflows/acat-paper-portfolio-ledger.yml

- [x] Add report schema.
- [x] Add syntax and focused-test steps to the existing workflow.
- [x] Verify workflow execution on the exact PR head.

### Task 3: Integration and evolution documentation

**Files:**
- Create: docs/ACAT-3A75-TESTNET-EXECUTION-CONTRACT.md
- Modify: docs/ACAT-INTEGRATION-REGISTRY.v1.yaml
- Modify: docs/ACAT-EVOLUTION-CORE-INTEGRATION-ARCHITECTURE.md
- Create: docs/superpowers/specs/2026-12-15-acat-3a75-testnet-execution-design.md
- Create: this plan.

- [x] Document the provider-neutral adapter boundary and explicit non-capabilities.
- [x] Document satellite capability scopes, event lineage and Q-Branch candidate review.
- [x] Validate registry syntax and review the complete PR diff.
