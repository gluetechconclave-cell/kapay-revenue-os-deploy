import { describe, expect, it } from 'vitest';
import { classifyAffiliateFinanceAging } from './affiliateFinanceAging';

describe('classifyAffiliateFinanceAging', () => {
  const commission = { id: 'c1', amount: 10, currency: 'USD', status: 'pending', expected_payout_at: '2026-12-06' };
  const payout = { id: 'p1', amount: 10, currency: 'USD', status: 'pending', requested_at: '2026-11-30', created_at: '2026-11-30T12:00:00Z' };

  it('classifies overdue, due soon, future and unscheduled pending commissions', () => {
    const result = classifyAffiliateFinanceAging([
      commission,
      { ...commission, id: 'c2', expected_payout_at: '2026-12-10' },
      { ...commission, id: 'c3', expected_payout_at: '2026-12-20' },
      { ...commission, id: 'c4', expected_payout_at: null },
      { ...commission, id: 'c5', status: 'approved' }
    ], [], '2026-12-07');
    expect(result.commissions.map(row => row.agingStatus)).toEqual([
      'overdue', 'due_soon', 'not_due', 'unscheduled', 'not_pending'
    ]);
    expect(result.commissions[1].daysUntilDue).toBe(3);
  });

  it('flags pending payouts at or beyond the stale threshold', () => {
    const result = classifyAffiliateFinanceAging([], [
      payout,
      { ...payout, id: 'p2', requested_at: '2026-12-02' },
      { ...payout, id: 'p3', status: 'paid' },
      { ...payout, id: 'p4', requested_at: null, created_at: 'invalid' }
    ], '2026-12-07');
    expect(result.payouts.map(row => row.agingStatus)).toEqual([
      'overdue', 'in_progress', 'not_pending', 'in_progress'
    ]);
    expect(result.payouts[0].ageDays).toBe(7);
    expect(result.payouts[3].ageDays).toBeNull();
  });

  it('uses UTC calendar dates and rejects invalid as-of dates', () => {
    expect(() => classifyAffiliateFinanceAging([], [], '2026-02-30')).toThrow();
    expect(classifyAffiliateFinanceAging([], [], '2026-12-07').payouts).toEqual([]);
  });
});
