#!/usr/bin/env bash
set -euo pipefail

identity="docs/sql/WORKSPACE-IDENTITY-CORE-DRAFT.sql"
membership="docs/sql/WORKSPACE-MEMBERSHIP-LIFECYCLE-G15-DRAFT.sql"
read_api="docs/sql/WORKSPACE-MEMBERSHIP-READ-API-G16-DRAFT.sql"
rate_limit="docs/sql/WORKSPACE-API-RATE-LIMIT-G18-DRAFT.sql"
audit="docs/sql/WORKSPACE-AUDIT-EVENTS-DRAFT.sql"
producers="docs/sql/WORKSPACE-MEMBERSHIP-AUDIT-PRODUCERS-G20-DRAFT.sql"
crm_add="docs/sql/CRM-TENANT-ADDITIVE-DRAFT.sql"
crm_rls="docs/sql/CRM-TENANT-RLS-DRAFT.sql"
disclaimer="react-app/src/LegalDisclaimer.tsx"

for file in "$identity" "$membership" "$read_api" "$rate_limit" "$audit" "$producers" "$crm_add" "$crm_rls" "$disclaimer"; do
  test -s "$file" || { echo "G38 missing required artifact: $file" >&2; exit 1; }
done

grep -Fq "existing_auth_profile_trigger_missing_or_changed" "$identity"
grep -Fq "tgfoid = 'public.handle_new_user()'::regprocedure" "$identity"
grep -Fq "create trigger on_auth_user_created_workspace" "$identity"
grep -Fq "set search_path = ''" "$identity"
grep -Fq "pgcrypto_must_be_installed_in_extensions_schema" "$membership"
grep -Fq "extensions.digest" "$membership"
grep -Fq "workspace_requires_an_active_owner" "$membership"
grep -Fq "pg_advisory_xact_lock" "$membership"
grep -Fq "verify_jwt = true" "supabase/config.toml"
grep -Fq "list_workspace_members" "$read_api"
! grep -Fq 'Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")' "supabase/functions/workspace-membership/index.ts"
grep -Fq "private.workspace_api_rate_limits" "$rate_limit"
grep -Fq "from public, anon, authenticated" "$rate_limit"
grep -Fq "public.workspace_audit_events" "$audit"
grep -Fq "member.role_changed" "$producers"
grep -Fq "create policy" "$crm_rls"
grep -Fq "as restrictive" "$crm_rls"
grep -Fq "with check" "$crm_rls"
grep -Fq "workspace_id uuid" "$crm_add"
grep -Fq "nullable" "$crm_add"
grep -Fq "Условия использования и развернутый дисклеймер" "$disclaimer"
grep -Fq "статьи 437 Гражданского кодекса РФ" "$disclaimer"
grep -Fq "Ничто в этом уведомлении не исключает" "$disclaimer"
grep -Fq 'LegalDisclaimer placement="registration"' "react-app/src/features/auth/AuthGate.tsx"
grep -Fq 'LegalDisclaimer placement="footer"' "react-app/src/main.tsx"

echo "G38 workspace foundation and legal disclaimer static contract: PASS"
