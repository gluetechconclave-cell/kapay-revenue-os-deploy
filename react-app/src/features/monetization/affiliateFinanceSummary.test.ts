import { describe, expect, it } from 'vitest';
import { calculateAffiliateFinanceSummary } from './affiliateFinanceSummary';

describe('calculateAffiliateFinanceSummary', () => {
  it('keeps commission states separate and computes cash result only from paid commissions', () => {
    const result = calculateAffiliateFinanceSummary([
      { amount: 100, currency: 'USD', status: 'pending' },
      { amount: 80, currency: 'USD', status: 'approved' },
      { amount: 40, currency: 'USD', status: 'paid' },
      { amount: 15, currency: 'USD', status: 'rejected' },
      { amount: 5, currency: 'USD', status: 'reversed' }
    ], [
      { amount: 12, currency: 'USD', status: 'incurred' },
      { amount: 3, currency: 'USD', status: 'refunded' },
      { amount: 50, currency: 'USD', status: 'planned' }
    ]);

    expect(result).toEqual([{
      currency: 'USD',
      pendingCommissions: 100,
      approvedCommissions: 80,
      paidCommissions: 40,
      rejectedCommissions: 15,
      reversedCommissions: 5,
      plannedExpenses: 50,
      incurredExpenses: 12,
      refundedExpenses: 3,
      netIncurredExpenses: 9,
      recognizedCommissions: 120,
      cashResult: 31
    }]);
  });

  it('never adds different currencies together', () => {
    const result = calculateAffiliateFinanceSummary([
      { amount: 100, currency: 'USD', status: 'paid' },
      { amount: 100, currency: 'EUR', status: 'paid' }
    ], []);

    expect(result.map(item => [item.currency, item.cashResult])).toEqual([
      ['EUR', 100],
      ['USD', 100]
    ]);
  });

  it('normalizes currency codes and isolates unknown currency', () => {
    const result = calculateAffiliateFinanceSummary([
      { amount: 10, currency: ' usd ', status: 'approved' },
      { amount: 2, currency: '', status: 'paid' }
    ], []);

    expect(result.map(item => item.currency)).toEqual(['UNKNOWN', 'USD']);
  });

  it('does not allow invalid negative or non-finite amounts to corrupt totals', () => {
    const result = calculateAffiliateFinanceSummary([
      { amount: -10, currency: 'USD', status: 'paid' },
      { amount: Number.NaN, currency: 'USD', status: 'approved' },
      { amount: 5, currency: 'USD', status: 'paid' }
    ], []);

    expect(result[0].paidCommissions).toBe(5);
    expect(result[0].recognizedCommissions).toBe(5);
    expect(result[0].cashResult).toBe(5);
  });

  it('returns an empty list when there are no ledger entries', () => {
    expect(calculateAffiliateFinanceSummary([], [])).toEqual([]);
  });
});
