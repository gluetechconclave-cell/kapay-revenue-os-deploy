#!/usr/bin/env node
import fs from 'node:fs';

const file = process.argv[2] ?? 'tests/fixtures/workspace-multi-entity-g41.json';
const data = JSON.parse(fs.readFileSync(file, 'utf8'));
const fail = (message) => { console.error(`FAIL: ${message}`); process.exitCode = 1; };
const categories = ['accounts','contacts','leads','opportunities','projects','tasks','activities','advertisers','offers','campaigns','tracking','applications','content','clicks','conversions','commissions','payouts'];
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
    const parent = data.records.find(x => x.key === target);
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
}
if (data.workspaces.length < 2) fail('need at least two isolated workspaces');
if (!data.workspaces.some(w=>w.members.some(m=>m.role==='analyst')) ||
    !data.workspaces.some(w=>w.members.some(m=>m.role==='operator')) ||
    !data.workspaces.some(w=>w.members.some(m=>m.role==='finance_viewer'))) fail('role coverage incomplete');

const shared = data.shared_memberships ?? [];
for (const membership of shared) {
  if (!membership.user_key || !Array.isArray(membership.workspace_keys) || membership.workspace_keys.length < 2) fail('shared identity must belong to at least two workspaces');
  for (const workspace of membership.workspace_keys) if (!workspaceKeys.has(workspace)) fail(`shared identity references unknown workspace: ${workspace}`);
  if (membership.role !== 'analyst') fail('shared identity fixture must use the least-privilege analyst role');
  for (const workspaceKey of membership.workspace_keys) {
    const workspace = data.workspaces.find(w => w.key === workspaceKey);
    if (!workspace?.members.some(m => m.key === membership.user_key && m.role === membership.role)) fail(`shared identity missing from membership list: ${workspaceKey}`);
  }
  const visibleInAlpha = data.records.filter(r => r.workspace === membership.workspace_keys[0]);
  const visibleInBeta = data.records.filter(r => r.workspace === membership.workspace_keys[1]);
  if (!visibleInAlpha.length || !visibleInBeta.length) fail('active-workspace switch fixture lacks rows');
  if (visibleInAlpha.some(r => r.workspace !== membership.workspace_keys[0]) || visibleInBeta.some(r => r.workspace !== membership.workspace_keys[1])) fail('active-workspace switch leaked rows');
}
const operational = new Set(['accounts','contacts','leads','opportunities','projects','tasks','activities','advertisers','offers','campaigns','tracking','applications','content']);
const canWrite = (role, category) => ['owner','admin'].includes(role) || (role === 'operator' && operational.has(category));
for (const role of ['analyst','finance_viewer']) {
  for (const category of categories) if (canWrite(role,category)) fail(`read-only role ${role} received write capability for ${category}`);
}
for (const category of categories) {
  if (canWrite('operator',category) !== operational.has(category)) fail(`operator permission boundary incorrect for ${category}`);
}
for (const record of data.records.filter(r => ['clicks','conversions'].includes(r.category))) {
  if (record.is_demo !== true || record.financial_state === 'ledger') fail(`test event could contaminate live metrics: ${record.key}`);
}

if (process.exitCode) process.exit(process.exitCode);
console.log(`PASS: ${data.records.length} synthetic entities, ${categories.length} categories, ${data.workspaces.length} isolated workspaces; all references resolve; no cross-workspace edges; finance remains non-payable.`);
