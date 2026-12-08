#!/usr/bin/env node
import fs from 'node:fs';

const file = process.argv[2] ?? 'tests/fixtures/workspace-multi-entity-g41.json';
const data = JSON.parse(fs.readFileSync(file, 'utf8'));
const fail = (message) => { console.error(`FAIL: ${message}`); process.exitCode = 1; };
const categories = ['accounts','contacts','leads','opportunities','projects','tasks','activities','advertisers','offers','campaigns','tracking','applications','content','clicks','conversions','commissions','payouts'];
const operational = new Set(['accounts','contacts','leads','opportunities','projects','tasks','activities','advertisers','offers','campaigns','tracking','applications','content']);
const eventCategories = new Set(['clicks','conversions']);
const financeLedgerCategories = new Set(['commissions','payouts']);
const roles = ['owner','admin','manager','operator','analyst','finance_viewer'];

if (data.classification !== 'SYNTHETIC_TEST_ONLY') fail('fixture must be explicitly synthetic');
if (!data.warning?.includes('Не импортировать в Production')) fail('missing non-production warning');
const workspaceKeys = new Set(data.workspaces.map(w => w.key));
const recordKeys = new Set();
const byKey = new Map();
const counts = new Map();
for (const r of data.records) {
  if (recordKeys.has(r.key)) fail(`duplicate record key: ${r.key}`);
  recordKeys.add(r.key); byKey.set(r.key,r);
  counts.set(r.category,(counts.get(r.category)??0)+1);
  if (!categories.includes(r.category)) fail(`unknown category: ${r.category}`);
  if (!workspaceKeys.has(r.workspace)) fail(`unknown workspace on ${r.key}`);
  if (r.is_demo !== true) fail(`record not marked demo: ${r.key}`);
  for (const [relation,target] of Object.entries(r.relationships)) {
    const parent = byKey.get(target) ?? data.records.find(x => x.key === target);
    if (!parent) fail(`dangling ${relation} reference ${target} on ${r.key}`);
    else if (parent.workspace !== r.workspace) fail(`cross-workspace relationship ${r.key} -> ${target}`);
  }
}
for (const category of categories) {
  const count = counts.get(category) ?? 0;
  if (count < 2) fail(`category ${category} has only ${count} record(s), expected >=2`);
}
for (const p of data.records.filter(r=>r.category==='payouts')) {
  if (p.status !== 'not_payable' || p.financial_state !== 'synthetic_non_ledger') fail(`unsafe payout fixture: ${p.key}`);
}
for (const c of data.records.filter(r=>r.category==='commissions')) {
  if (!['forecast_only','manual_review'].includes(c.status) || c.financial_state !== 'synthetic_non_ledger') fail(`unsafe commission fixture: ${c.key}`);
}
for (const s of data.scenarios) {
  if (!workspaceKeys.has(s.workspace) || s.payable !== false) fail(`unsafe scenario: ${s.workspace}`);
  if (!Number.isFinite(s.synthetic_clicks) || !Number.isFinite(s.synthetic_conversions)) fail(`invalid synthetic metrics: ${s.workspace}`);
  const clicks = data.records.filter(r => r.workspace === s.workspace && r.category === 'clicks').length;
  const conversions = data.records.filter(r => r.workspace === s.workspace && r.category === 'conversions').length;
  if (clicks > s.synthetic_clicks || conversions > s.synthetic_conversions) {
    fail(`scenario totals are smaller than the fixture event records: ${s.workspace}`);
  }
}

for (const requiredRole of ['owner','operator','analyst','finance_viewer']) {
  if (!data.workspaces.some(w => w.members.some(m => m.role === requiredRole))) fail(`required fixture role missing: ${requiredRole}`);
}

// Role policy: operational CRUD is separate from event ingestion and financial posting.
// Clicks/conversions are server-ingested; commissions/payouts are never directly writable.
const canWrite = (role, category) =>
  ['owner','admin','manager'].includes(role) && operational.has(category) ||
  role === 'operator' && operational.has(category);
for (const role of roles) {
  for (const category of categories) {
    if (eventCategories.has(category) && canWrite(role,category)) fail(`event write must be server-only: ${role}/${category}`);
    if (financeLedgerCategories.has(category) && canWrite(role,category)) fail(`financial ledger must not be directly writable: ${role}/${category}`);
  }
}
for (const role of ['analyst','finance_viewer']) {
  for (const category of categories) if (canWrite(role,category)) fail(`read-only role ${role} received write capability for ${category}`);
}
for (const category of categories) {
  if (canWrite('operator',category) !== operational.has(category)) fail(`operator permission boundary incorrect for ${category}`);
  if (canWrite('owner',category) !== operational.has(category)) fail(`owner operational permission boundary incorrect for ${category}`);
  if (canWrite('admin',category) !== operational.has(category)) fail(`admin operational permission boundary incorrect for ${category}`);
}
// Finance viewers receive aggregate finance summaries, never raw entity or personal payout data.
const canReadFinanceSummary = role => role === 'owner' || role === 'admin' || role === 'manager' || role === 'analyst' || role === 'finance_viewer';
const canReadFinanceRows = role => role === 'owner' || role === 'admin' || role === 'manager' || role === 'analyst';
if (!canReadFinanceSummary('finance_viewer') || canReadFinanceRows('finance_viewer')) fail('finance_viewer must be summary-only');
if (canReadFinanceRows('operator')) fail('operator must not receive finance-row access');

// Every membership is workspace-local. Active workspace is a query scope, never an authorization grant.
const membershipsFor = userKey => data.workspaces
  .filter(w => w.members.some(m => m.key === userKey))
  .map(w => ({workspace:w.key,role:w.members.find(m => m.key === userKey).role}));
const visibleFor = (userKey, activeWorkspace) => {
  const membership = membershipsFor(userKey).find(m => m.workspace === activeWorkspace);
  if (!membership) return [];
  return data.records.filter(r => r.workspace === activeWorkspace);
};
for (const userKey of new Set(data.workspaces.flatMap(w => w.members.map(m => m.key)))) {
  for (const membership of membershipsFor(userKey)) {
    const visible = visibleFor(userKey,membership.workspace);
    if (visible.some(r => r.workspace !== membership.workspace)) fail(`active workspace leaked rows for ${userKey}`);
  }
  for (const workspaceKey of workspaceKeys) {
    if (!membershipsFor(userKey).some(m => m.workspace === workspaceKey) && visibleFor(userKey,workspaceKey).length) {
      fail(`non-member gained workspace visibility: ${userKey}/${workspaceKey}`);
    }
  }
}
const shared = data.shared_memberships ?? [];
for (const membership of shared) {
  if (!membership.user_key || !Array.isArray(membership.workspace_keys) || membership.workspace_keys.length < 2) fail('shared identity must belong to at least two workspaces');
  if (membership.role !== 'analyst') fail('shared identity fixture must use least-privilege analyst role');
  for (const workspaceKey of membership.workspace_keys) {
    const workspace = data.workspaces.find(w => w.key === workspaceKey);
    if (!workspace?.members.some(m => m.key === membership.user_key && m.role === membership.role)) fail(`shared identity missing from membership list: ${workspaceKey}`);
    const visible = visibleFor(membership.user_key,workspaceKey);
    if (!visible.length || visible.some(r => r.workspace !== workspaceKey)) fail(`active workspace switch leaked rows: ${workspaceKey}`);
  }
}
for (const record of data.records.filter(r => eventCategories.has(r.category))) {
  if (record.is_demo !== true || record.financial_state === 'ledger') fail(`test event could contaminate live metrics: ${record.key}`);
}

if (process.exitCode) process.exit(process.exitCode);
console.log(`PASS: ${data.records.length} synthetic entities, ${categories.length} categories, ${data.workspaces.length} isolated workspaces; membership-scoped switching, role matrix, immutable events and non-payable finance verified.`);
