export interface PayoutEntry {
  id: string;
  amount: number;
  currency: string;
  status: string;
}

export interface PayoutCommissionEntry {
  payout_id: string | null;
  amount: number;
  currency: string;
}

export interface PayoutReconciliation {
  payoutId: string;
  payoutAmount: number;
  payoutCurrency: string;
  linkedCommissionAmount: number;
  linkedCommissionCurrency: string | null;
  linkedCommissionCount: number;
  difference: number | null;
  status: 'unlinked' | 'currency_mismatch' | 'amount_mismatch' | 'matched';
}

function normalizedCurrency(currency: string): string {
  return currency.trim().toUpperCase();
}

/**
 * Reconciles the explicit affiliate_commissions.payout_id relationship.
 * Does not treat payout rows as extra income and never guesses a link.
 */
export function reconcileAffiliatePayouts(
  payouts: PayoutEntry[],
  commissions: PayoutCommissionEntry[]
): PayoutReconciliation[] {
  return (payouts ?? []).map(payout => {
    const linked = (commissions ?? []).filter(item => item.payout_id === payout.id);
    const payoutCurrency = normalizedCurrency(payout.currency);
    const currencies = [...new Set(linked.map(item => normalizedCurrency(item.currency)))];
    const linkedCommissionCurrency = currencies.length === 1 ? currencies[0] : currencies.length > 1 ? 'MIXED' : null;
    const linkedCommissionAmount = linked.reduce((total, item) => {
      return total + (Number.isFinite(item.amount) && item.amount >= 0 ? item.amount : 0);
    }, 0);

    let status: PayoutReconciliation['status'] = 'matched';
    let difference: number | null = payout.amount - linkedCommissionAmount;
    if (linked.length === 0) {
      status = 'unlinked';
      difference = null;
    } else if (currencies.length !== 1 || linkedCommissionCurrency !== payoutCurrency) {
      status = 'currency_mismatch';
      difference = null;
    } else if (!Number.isFinite(payout.amount) || payout.amount < 0 || Math.abs(difference) > 0.010000001) {
      status = 'amount_mismatch';
    }

    return {
      payoutId: payout.id,
      payoutAmount: payout.amount,
      payoutCurrency,
      linkedCommissionAmount,
      linkedCommissionCurrency,
      linkedCommissionCount: linked.length,
      difference,
      status
    };
  });
}
