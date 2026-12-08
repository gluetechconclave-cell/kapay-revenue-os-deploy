import { describe, expect, it } from 'vitest';
import { visibleAuditDomains } from './workspaceAuditApi';

describe('workspace audit role domains', () => {
  it('limits managers and analysts to operations events', () => {
    expect(visibleAuditDomains((permission) => permission === 'audit.operations.read')).toEqual(['operations']);
  });

  it('limits finance viewers to finance events', () => {
    expect(visibleAuditDomains((permission) => permission === 'audit.finance.read')).toEqual(['finance']);
  });

  it('allows owners and admins to read all three domains', () => {
    expect(visibleAuditDomains(() => true)).toEqual(['operations', 'finance', 'security']);
  });

  it('fails closed when no audit permission is granted', () => {
    expect(visibleAuditDomains(() => false)).toEqual([]);
  });
});
