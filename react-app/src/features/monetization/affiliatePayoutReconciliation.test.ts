import { describe, expect, it } from 'vitest';
import { reconcileAffiliatePayouts } from './affiliatePayoutReconciliation';

describe('reconcileAffiliatePayouts', () => {
  const payout = { id: 'p-1', amount: 100, currency: 'USD', status: 'paid' };

  it('matches a payout to commissions explicitly linked by payout_id', () => {
    expect(reconcileAffiliatePayouts([payout], [
      { payout_id: 'p-1', amount: 40, currency: 'USD' },
      { payout_id: 'p-1', amount: 60, currency: 'usd' },
      { payout_id: null, amount: 500, currency: 'USD' }
    ])).toEqual([{
      payoutId: 'p-1',
      payoutAmount: 100,
      payoutCurrency: 'USD',
      linkedCommissionAmount: 100,
      linkedCommissionCurrency: 'USD',
      linkedCommissionCount: 2,
      difference: 0,
      status: 'matched'
    }]);
  });

  it('flags amount differences without hiding the difference', () => {
    const [result] = reconcileAffiliatePayouts([payout], [
      { payout_id: 'p-1', amount: 90, currency: 'USD' }
    ]);
    expect(result.status).toBe('amount_mismatch');
    expect(result.difference).toBe(10);
  });

  it('flags currency mismatches and mixed linked currencies', () => {
    const [mismatch] = reconcileAffiliatePayouts([payout], [
      { payout_id: 'p-1', amount: 100, currency: 'EUR' }
    ]);
    const [mixed] = reconcileAffiliatePayouts([payout], [
      { payout_id: 'p-1', amount: 50, currency: 'USD' },
      { payout_id: 'p-1', amount: 50, currency: 'EUR' }
    ]);
    expect(mismatch.status).toBe('currency_mismatch');
    expect(mixed.status).toBe('currency_mismatch');
  });

  it('does not invent relationships when no commissions reference the payout', () => {
    const [result] = reconcileAffiliatePayouts([payout], [
      { payout_id: null, amount: 100, currency: 'USD' }
    ]);
    expect(result.status).toBe('unlinked');
    expect(result.difference).toBeNull();
  });

  it('uses a one-cent tolerance for decimal rounding', () => {
    const [result] = reconcileAffiliatePayouts([{ ...payout, amount: 100.01 }], [
      { payout_id: 'p-1', amount: 100, currency: 'USD' }
    ]);
    expect(result.status).toBe('matched');
  });
});
