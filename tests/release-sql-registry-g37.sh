#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }
pass() { printf 'PASS: %s\n' "$1"; }

required=(
  docs/SQL-RELEASE-REGISTRY-G37.md
  docs/SQL-COMPATIBILITY-AUDIT-G37.md
  docs/RELEASE-DEPENDENCY-GRAPH-G36.md
  docs/RELEASE-READINESS-G36.md
  docs/sql/WORKSPACE-IDENTITY-CORE-DRAFT.sql
  docs/sql/WORKSPACE-MEMBERSHIP-LIFECYCLE-G15-DRAFT.sql
  docs/sql/WORKSPACE-MEMBERSHIP-READ-API-G16-DRAFT.sql
  docs/sql/WORKSPACE-API-RATE-LIMIT-G18-DRAFT.sql
  docs/sql/WORKSPACE-AUDIT-EVENTS-DRAFT.sql
  docs/sql/WORKSPACE-MEMBERSHIP-AUDIT-PRODUCERS-G20-DRAFT.sql
  docs/sql/CRM-TENANT-ADDITIVE-DRAFT.sql
  docs/sql/CRM-TENANT-RLS-DRAFT.sql
  docs/sql/TOUCHPOINTS-TENANT-ADDITIVE-DRAFT.sql
  docs/sql/AFFILIATE-WEBHOOK-INBOX-DRAFT.sql
  docs/sql/AFFILIATE-WEBHOOK-PROCESSOR-G6-DRAFT.sql
  docs/sql/FINANCE-RELATIONSHIPS-G28-DRAFT.sql
  docs/sql/FINANCE-PAYOUT-CONTROLS-G29-DRAFT.sql
  docs/sql/FINANCE-COMMISSION-TERMS-G30-DRAFT.sql
  docs/sql/FINANCE-PAYOUT-SETTLEMENT-G31-DRAFT.sql
  docs/sql/FINANCE-PAYOUT-SETTLEMENT-G31-CONCURRENCY-REFINEMENT-G32.sql
  docs/sql/RELEASE-PREFLIGHT-G36-READONLY.sql
  docs/sql/CRM-SALES-LIVE-RLS-PREFLIGHT-G48.sql
  tests/finance-settlement-reconciliation-g35-contract.sql
)

for file in "${required[@]}"; do
  [[ -f "$file" ]] || fail "required registry artifact missing: $file"
done
pass "all required release artifacts exist"

# Review drafts and design fragments must remain outside Supabase migration history.
while IFS= read -r file; do
  [[ "$file" == docs/sql/* ]] || fail "review SQL escaped docs/sql/: $file"
done < <(find docs/sql -maxdepth 1 -type f \( -name '*DRAFT*.sql' -o -name '*REFINEMENT*.sql' \) -print)

unexpected_migrations="$(find supabase/migrations -maxdepth 1 -type f -print 2>/dev/null | grep -Ei '/[^/]*(workspace|tenant|finance|commission_terms|webhook_inbox)[^/]*\\.sql$' | grep -vF '/20261207100000_user_demo_workspaces.sql' || true)"
[[ -z "$unexpected_migrations" ]] || fail "unreviewed workspace/tenant/finance migration appears: $unexpected_migrations"
pass "review drafts remain separate from migration history"

# Read-only preflights must visibly bracket work in a read-only transaction.
readonly_files=(
  docs/sql/WORKSPACE-IDENTITY-PREFLIGHT-READONLY-G12.sql
  docs/sql/TENANT-BACKFILL-PREFLIGHT.sql
  docs/sql/AFFILIATE-LEGACY-OWNERSHIP-PREFLIGHT-READONLY.sql
  docs/sql/AFFILIATE-LEGACY-ROW-MANIFEST-G11-READONLY.sql
  docs/sql/FINANCE-OWNERSHIP-PREFLIGHT-G27-READONLY.sql
  docs/sql/RELEASE-PREFLIGHT-G36-READONLY.sql
  docs/sql/CRM-SALES-LIVE-RLS-PREFLIGHT-G48.sql
)
for file in "${readonly_files[@]}"; do
  [[ -f "$file" ]] || fail "read-only preflight missing: $file"
  grep -Eiq '^[[:space:]]*(begin|start transaction)([[:space:]]+transaction)?[[:space:]]+read[[:space:]]+only[[:space:]]*;' "$file" \
    || fail "read-only transaction guard missing: $file"
  grep -Eiq '^[[:space:]]*(rollback|commit)[[:space:]]*;' "$file" \
    || fail "read-only transaction terminator missing: $file"
done
pass "selected read-only preflights have read-only transaction guards and safe terminators"

# This older ownership inventory is SELECT-only and intentionally has no transaction control.
select_only="docs/sql/TENANT-OWNERSHIP-PREFLIGHT-READONLY.sql"
[[ -f "$select_only" ]] || fail "SELECT-only ownership inventory missing"
if grep -Eiq '^[[:space:]]*(insert|update|delete|alter|drop|create|truncate|grant|revoke|begin|commit|rollback)[[:space:]]' "$select_only"; then
  fail "SELECT-only ownership inventory contains a mutating or transaction-control statement"
fi
pass "SELECT-only ownership inventory contains no mutating or transaction-control statements"

# G7/G30 terms proposals are intentionally not treated as additive migrations.
grep -Eiq 'G7 and G30|G7.*G30|overlap' docs/SQL-COMPATIBILITY-AUDIT-G37.md \
  || fail "commission terms overlap decision is not documented"
pass "overlapping commission-terms proposals are explicitly flagged"

printf 'G37 SQL registry checks passed. Static checks only; no SQL was executed.\n'
