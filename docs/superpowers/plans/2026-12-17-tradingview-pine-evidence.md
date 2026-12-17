# ACAT TradingView Pine Evidence Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a read-only Pine Script v6 cross-venue evidence emitter and an offline-validated JSON contract to the existing ACAT repository.

**Architecture:** Pine compares the chart feed with one configurable reference symbol using prior completed bars, then optionally emits a versioned JSON event. A Ruby standard-library validator checks the event offline; no webhook receiver, database write, or execution path is activated.

**Tech Stack:** Pine Script v6, JSON Schema 2020-12, Ruby 3.3 standard library, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-17-tradingview-pine-evidence-design.md`

## Global Constraints

- TradingView is corroborating evidence only; Binance/venue canonical feeds remain authoritative.
- Pine alerts are disabled by default.
- Use prior completed bars and confirmed chart-bar alert cadence.
- No API keys, HMAC secrets, webhook URL, account data, order API, or trading authority in Pine.
- No new Worker, database, paid service, or production mutation.
- Volume is recorded, not compared across venues.
- Static CI checks do not count as Pine Editor compilation.

## Review Focus

- Missing reference bars must produce a non-ready status, not silently reuse stale values.
- Timeframe/bar timestamp mismatch must not be classified as a pass.
- NaN/na numeric values must never be serialized as invalid JSON numbers.
- Divergence exactly at the configured tolerance must have deterministic boundary behavior.
- The payload must never claim source authentication or execution authority.

---

### Task 1: Pine Script v6 evidence emitter

**Files:**
- Create: `integrations/tradingview/acat_market_data_integrity_v1.pine`
- Test: `tests/acat-tradingview-evidence-contract-test.rb`

**Interfaces:**
- Produces a JSON event conforming to `acat.tradingview.market-evidence` v1.
- Alert generation is gated by an explicit `Enable JSON alerts` input, default false.

- [x] **Step 1: Write static contract tests** for the Pine v6 header, confirmed-bar sampling, gaps/lookahead policy, alert cadence, disabled-by-default input, and absence of order/strategy functions. Add the focused GitHub Actions workflow in this task so the remote test runner can provide the RED/GREEN evidence; Task 3 extends it with schema validation.
- [x] **Step 2: Run tests and verify RED** because the Pine file does not exist.
- [x] **Step 3: Implement the Pine indicator** with chart/reference OHLCV, timestamp alignment, OHLC validation, deviation-bps calculation, table status, and dynamic JSON alert.
- [x] **Step 4: Run tests and verify GREEN**; static tests must pass. Do not claim Pine compilation.
- [x] **Step 5: Commit** the Pine source, static contract tests, and their focused workflow.

### Task 2: JSON schema and Ruby evidence validator

**Files:**
- Create: `docs/schemas/acat-tradingview-market-evidence.schema.json`
- Create: `scripts/acat-tradingview-evidence-contract.rb`
- Create: `tests/fixtures/acat-tradingview-market-evidence-valid.json`
- Modify: `tests/acat-tradingview-evidence-contract-test.rb`

**Interfaces:**
- `ACATTradingViewEvidenceContract.evaluate(input)` returns a deterministic report with `accept`, `hold`, or `quarantine`.
- A valid event is accepted as corroborating evidence only; execution authority remains false.

- [x] **Step 1: Add failing tests** for valid evidence, missing reference, timestamp mismatch, OHLC invariant failure, malformed numeric values, over-tolerance divergence, and authority denial.
- [x] **Step 2: Run tests and verify RED** for the missing validator/fixture.
- [x] **Step 3: Implement the schema, fixture, and Ruby validator** using only Ruby standard library.
- [x] **Step 4: Run the focused test file** and verify GREEN.
- [x] **Step 5: Commit** schema, validator, fixture, and tests.

### Task 3: Registry, workflow, and operational notes

**Files:**
- Modify: `docs/ACAT-INTEGRATION-REGISTRY.v1.yaml`
- Create: `docs/ACAT-TRADINGVIEW-PINE-EVIDENCE.md`
- Create: `.github/workflows/acat-tradingview-evidence.yml`

- [x] **Step 1: Add a failing registry/static workflow test** for the TradingView evidence entry and disabled receiver state.
- [x] **Step 2: Run test and verify RED.**
- [x] **Step 3: Add the registry entry, operator instructions, and focused CI workflow** that runs Ruby tests and parses the JSON schema.
- [x] **Step 4: Run focused tests and schema parse**; verify GREEN.
- [x] **Step 5: Commit** docs, registry, and workflow.

### Task 4: AGI competency contract and multi-level evidence roadmap

**Files:**
- Create: `docs/ACAT-TRADINGVIEW-AGI-COMPETENCY.md`
- Modify: `docs/ACAT-EVOLUTION-CORE-INTEGRATION-ARCHITECTURE.md`
- Modify: `tests/acat-tradingview-evidence-contract-test.rb`

- [x] **Step 1: Add failing tests** for the specialist competency roles, evidence levels, and execution boundary.
- [x] **Step 2: Run tests and verify RED** while the competency contract and architecture section are absent.
- [x] **Step 3: Add the competency matrix, evidence-fusion procedure, activation gates, and architecture reference.**
- [x] **Step 4: Run the focused suite** and verify GREEN.
- [x] **Step 5: Commit** the competency and architecture documentation.

## Final Verification

- [x] Run `ruby tests/acat-tradingview-evidence-contract-test.rb`.
- [x] Parse the schema and fixture with Ruby JSON.
- [x] Verify the Pine static contract test.
- [x] Verify exact PR-head workflow result.
- [ ] Pine Editor compile = pending operator/TradingView validation.
- [ ] Webhook receiver = not connected.
- [ ] Production deployment = not performed.


## Execution Notes (2026-12-17)

- The repository is being edited through isolated GitHub feature branches because no local repository worktree is available in this session.
- Focused GitHub Actions result on exact PR #156 head `fb0c4234e56aed0832bf792baf33aaf834eed053`: 23 runs, 88 assertions, 0 failures, 0 errors, 0 skips.
- JSON Schema and fixture JSON parsing passed; the focused workflow YAML parses successfully.
- The central integration registry has a pre-existing YAML parse failure in the ACAT 3A.26 section at line 1329. The same lines exist on main, so this is not introduced by this branch. The new TradingView record is placed in the integrations list and checked textually; full registry parsing is explicitly not claimed. Tracking issue: #157.
- Pine Script Editor compilation remains pending because TradingView compiler/account access is not connected. The static Pine checks are not a compiler.
- The deployed Cloudflare Worker remains unchanged. TradingView POST receiver and alert delivery remain disconnected. The AGI competency contract defines seven bounded roles and L0–L5 evidence stages; L2–L4 are pending canonical formula and ingress discovery, while L5 execution remains denied.
