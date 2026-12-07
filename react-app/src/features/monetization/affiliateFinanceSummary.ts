export type CommissionStatus = 'pending' | 'approved' | 'rejected' | 'paid' | 'reversed';
export type ExpenseStatus = 'planned' | 'incurred' | 'refunded';

export interface CommissionEntry {
  amount: number;
  currency: string;
  status: CommissionStatus;
}

export interface ExpenseEntry {
  amount: number;
  currency: string;
  status: ExpenseStatus;
}

export interface CurrencyFinanceSummary {
  currency: string;
  pendingCommissions: number;
  approvedCommissions: number;
  paidCommissions: number;
  rejectedCommissions: number;
  reversedCommissions: number;
  plannedExpenses: number;
  incurredExpenses: number;
  refundedExpenses: number;
  netIncurredExpenses: number;
  recognizedCommissions: number;
  cashResult: number;
}

function safeAmount(amount: number): number {
  return Number.isFinite(amount) && amount >= 0 ? amount : 0;
}

/**
 * Produces separate, currency-specific operational totals.
 * Payout ledger rows are intentionally excluded: they may represent settlement
 * of commissions already counted as paid and must not be double-counted.
 * No FX conversion or tax estimate is performed.
 */
export function calculateAffiliateFinanceSummary(
  commissions: CommissionEntry[],
  expenses: ExpenseEntry[]
): CurrencyFinanceSummary[] {
  const summaries = new Map<string, CurrencyFinanceSummary>();
  const getSummary = (rawCurrency: string) => {
    const currency = rawCurrency.trim().toUpperCase() || 'UNKNOWN';
    let summary = summaries.get(currency);
    if (!summary) {
      summary = {
        currency,
        pendingCommissions: 0,
        approvedCommissions: 0,
        paidCommissions: 0,
        rejectedCommissions: 0,
        reversedCommissions: 0,
        plannedExpenses: 0,
        incurredExpenses: 0,
        refundedExpenses: 0,
        netIncurredExpenses: 0,
        recognizedCommissions: 0,
        cashResult: 0
      };
      summaries.set(currency, summary);
    }
    return summary;
  };

  for (const commission of commissions ?? []) {
    const summary = getSummary(commission.currency);
    const amount = safeAmount(commission.amount);
    switch (commission.status) {
      case 'pending': summary.pendingCommissions += amount; break;
      case 'approved': summary.approvedCommissions += amount; break;
      case 'paid': summary.paidCommissions += amount; break;
      case 'rejected': summary.rejectedCommissions += amount; break;
      case 'reversed': summary.reversedCommissions += amount; break;
    }
  }

  for (const expense of expenses ?? []) {
    const summary = getSummary(expense.currency);
    const amount = safeAmount(expense.amount);
    switch (expense.status) {
      case 'planned': summary.plannedExpenses += amount; break;
      case 'incurred': summary.incurredExpenses += amount; break;
      case 'refunded': summary.refundedExpenses += amount; break;
    }
  }

  return [...summaries.values()].map(summary => {
    summary.netIncurredExpenses = summary.incurredExpenses - summary.refundedExpenses;
    summary.recognizedCommissions = summary.approvedCommissions + summary.paidCommissions;
    summary.cashResult = summary.paidCommissions - summary.netIncurredExpenses;
    return summary;
  }).sort((a, b) => a.currency.localeCompare(b.currency));
}
