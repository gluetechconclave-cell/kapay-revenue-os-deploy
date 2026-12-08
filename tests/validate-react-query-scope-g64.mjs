import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const source = (relativePath) => readFileSync(fileURLToPath(new URL(relativePath, import.meta.url)), 'utf8');
const failures = [];
const hooks = [
  ['accounts', '../react-app/src/features/accounts/useAccounts.ts'],
  ['contacts', '../react-app/src/features/contacts/useContacts.ts'],
  ['activities', '../react-app/src/features/activities/useActivities.ts'],
  ['leads', '../react-app/src/features/leads/useLeads.ts'],
  ['opportunities', '../react-app/src/features/opportunities/useOpportunities.ts'],
  ['tasks', '../react-app/src/features/tasks/useTasks.ts'],
  ['delivery projects', '../react-app/src/features/delivery-projects/useDeliveryProjects.ts']
];

for (const [label, path] of hooks) {
  const code = source(path);
  if (!code.includes('.select(')) failures.push(label + ': missing explicit projection');
  if (/\.select\\s*\\(\\s*['\`]\\s*\\*\\s*['\`]\\s*\\)/.test(code)) failures.push(label + ': wildcard projection is forbidden');
  if (!code.includes('user?.id') && !code.includes('user.id')) failures.push(label + ': query key/context does not include user identity');
  if (!code.includes('workspaceQueryKey') || !code.includes('requireWorkspaceScope')) failures.push(label + ': workspace scope helper is missing');
  if (!/\\.eq\\(\\s*['\"]workspace_id['\"]\\s*,\\s*workspaceId\\s*\\)/.test(code)) failures.push(label + ': workspace predicate is missing');
}

const directions = source('../react-app/src/features/directions/useDirections.ts');
if (!directions.includes(".select('id,code,name')")) failures.push('directions: catalog projection changed unexpectedly');
if (!directions.includes("queryKey: ['directions', user?.id]")) failures.push('directions: user-scoped query key is missing');

const monetization = source('../react-app/src/features/monetization/MonetizationWorkspace.tsx');
if (!monetization.includes('queryKey: [table, user?.id, directionId, workspaceId]')) failures.push('affiliate finance: query key must include user, direction and workspace');
if (!monetization.includes('assertAffiliateWorkspaceScope(table, workspaceMode, workspaceId)')) failures.push('affiliate finance: fail-closed workspace guard is missing');
if (!monetization.includes(".eq('direction_id', directionId)")) failures.push('affiliate finance: direction predicate is missing');

const affiliateContract = source('../react-app/src/features/monetization/affiliateWorkspaceDataContract.ts');
for (const table of ['affiliate_campaigns', 'affiliate_content', 'affiliate_tracking_links']) {
  if (!affiliateContract.includes("'" + table + "'")) failures.push('affiliate contract: expected browser-writable table missing: ' + table);
}
for (const table of ['affiliate_clicks', 'affiliate_conversions']) {
  if (!affiliateContract.includes("'" + table + "'")) failures.push('affiliate contract: server-ingested event table missing: ' + table);
}
if (failures.length) {
  console.error('React data-access architecture checks failed:');
  for (const failure of failures) console.error('- ' + failure);
  process.exitCode = 1;
} else {
  console.log('React data-access architecture checks passed (8 hooks + affiliate workspace contract).');
}
