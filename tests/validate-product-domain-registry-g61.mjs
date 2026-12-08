#!/usr/bin/env node
import fs from 'node:fs';

const path = process.argv[2] ?? 'tests/fixtures/product-domain-registry-g61.json';
const registry = JSON.parse(fs.readFileSync(path, 'utf8'));
const fail = (message) => { console.error(`FAIL: ${message}`); process.exitCode = 1; };
const expected = [
  'accounts','activities','affiliate_advertisers','affiliate_applications','affiliate_campaigns',
  'affiliate_clicks','affiliate_commissions','affiliate_content','affiliate_conversions','affiliate_expenses',
  'affiliate_networks','affiliate_offers','affiliate_payout_routes','affiliate_payouts','affiliate_programs',
  'affiliate_tracking_links','audit_log','contacts','delivery_projects','directions','leads','offers',
  'opportunities','profiles','tasks','touchpoints','user_affiliate_payout_profiles',
  'user_financial_instruments','user_financial_profiles','user_tax_scenarios'
];
const allowedSensitivity = new Set([
  'internal_catalog','business_confidential','commercial_confidential','personal_data',
  'behavioral_event','financial_restricted','highly_sensitive_personal_finance','security_audit'
]);
const allowedScope = new Set([
  'shared_entity_pending_workspace_and_direction_mapping','inherits_parent_scope_only_after_explicit_mapping',
  'direction_scoped','authenticated_catalog_read_current_policy','user_owned','append_only_server_owned',
  'append_only_server_ingested','server_posted_immutable_ledger','server_or_approved_finance_workflow',
  'server_managed_sensitive_route','server_controlled_state_machine'
]);
if (registry.classification !== 'SCHEMA_INVENTORY_NOT_AUTHORIZATION') fail('registry must not be represented as an authorization policy');
if (!registry.warning?.includes('not an authorization policy')) fail('missing non-authorization warning');
const rows = registry.tables ?? [];
const names = rows.map(row => row.table);
if (new Set(names).size !== names.length) fail('duplicate table entry');
for (const table of expected) if (!names.includes(table)) fail(`missing live public table: ${table}`);
for (const table of names) if (!expected.includes(table)) fail(`unreviewed table entry: ${table}`);
for (const row of rows) {
  if (!row.domain || !row.gate) fail(`missing domain/gate: ${row.table}`);
  if (!allowedSensitivity.has(row.sensitivity)) fail(`unknown sensitivity: ${row.table}`);
  if (!allowedScope.has(row.scope_model)) fail(`unknown scope model: ${row.table}/${row.scope_model}`);
  if (!Array.isArray(row.observed_scope_columns)) fail(`scope columns must be an array: ${row.table}`);
}
for (const table of ['accounts','contacts']) {
  const row = rows.find(item => item.table === table);
  if (!row.scope_model.includes('pending')) fail(`${table} must remain marked as unresolved tenant scope`);
  if (!row.gate.includes('user_confirmed')) fail(`${table} requires owner decision gate`);
}
for (const table of ['user_financial_profiles','user_financial_instruments','user_tax_scenarios','user_affiliate_payout_profiles']) {
  const row = rows.find(item => item.table === table);
  if (row.scope_model !== 'user_owned') fail(`${table} must remain user-owned`);
  if (row.sensitivity !== 'highly_sensitive_personal_finance') fail(`${table} must be highly sensitive`);
}
for (const table of ['affiliate_clicks','affiliate_conversions']) {
  const row = rows.find(item => item.table === table);
  if (row.scope_model !== 'append_only_server_ingested') fail(`${table} must be server-ingested`);
}
for (const table of ['affiliate_commissions','affiliate_payouts']) {
  const row = rows.find(item => item.table === table);
  if (row.sensitivity !== 'financial_restricted') fail(`${table} must be finance-restricted`);
}
if (rows.length !== expected.length) fail(`expected ${expected.length} tables, found ${rows.length}`);
if (!process.exitCode) console.log(`PASS: ${rows.length} public tables mapped; unresolved CRM scope and sensitive finance invariants preserved.`);
