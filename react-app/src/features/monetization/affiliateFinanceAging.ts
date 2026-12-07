export interface AgingCommission {
  id: string;
  amount: number;
  currency: string;
  status: string;
  expected_payout_at: string | null;
}
export interface AgingPayout {
  id: string;
  amount: number;
  currency: string;
  status: string;
  requested_at: string | null;
  created_at: string;
}
export type CommissionAgingStatus = 'overdue' | 'due_soon' | 'unscheduled' | 'not_due' | 'not_pending';
export type PayoutAgingStatus = 'overdue' | 'in_progress' | 'not_pending';
export interface CommissionAgingRow extends AgingCommission {
  daysUntilDue: number | null;
  agingStatus: CommissionAgingStatus;
}
export interface PayoutAgingRow extends AgingPayout {
  ageDays: number | null;
  agingStatus: PayoutAgingStatus;
}
function utcDay(value: string): number | null {
  if (!/^\\d{4}-\\d{2}-\\d{2}$/.test(value)) return null;
  const time = Date.parse(value + 'T00:00:00.000Z');
  return Number.isFinite(time) ? Math.floor(time / 86_400_000) : null;
}
function validDay(value: string | null | undefined): number | null {
  if (!value) return null;
  const day = utcDay(value.slice(0, 10));
  return day !== null && new Date(day * 86_400_000).toISOString().slice(0, 10) === value.slice(0, 10) ? day : null;
}
/** Uses an explicit UTC calendar date so results are deterministic in tests and across user timezones. */
export function classifyAffiliateFinanceAging(
  commissions: AgingCommission[],
  payouts: AgingPayout[],
  asOfDate: string,
  dueSoonDays = 7,
  stalePayoutDays = 7
): { commissions: CommissionAgingRow[]; payouts: PayoutAgingRow[] } {
  const today = validDay(asOfDate);
  if (today === null) throw new Error('asOfDate must be a valid YYYY-MM-DD date');
  const commissionRows = (commissions ?? []).map(item => {
    if (item.status !== 'pending') return { ...item, daysUntilDue: null, agingStatus: 'not_pending' as const };
    const due = validDay(item.expected_payout_at);
    if (due === null) return { ...item, daysUntilDue: null, agingStatus: 'unscheduled' as const };
    const daysUntilDue = due - today;
    const agingStatus = daysUntilDue < 0 ? 'overdue' : daysUntilDue <= dueSoonDays ? 'due_soon' : 'not_due';
    return { ...item, daysUntilDue, agingStatus } as CommissionAgingRow;
  });
  const payoutRows = (payouts ?? []).map(item => {
    if (!['pending', 'processing'].includes(item.status)) return { ...item, ageDays: null, agingStatus: 'not_pending' as const };
    const requested = validDay(item.requested_at) ?? validDay(item.created_at);
    if (requested === null) return { ...item, ageDays: null, agingStatus: 'in_progress' as const };
    const ageDays = Math.max(0, today - requested);
    return { ...item, ageDays, agingStatus: ageDays >= stalePayoutDays ? 'overdue' as const : 'in_progress' as const };
  });
  return { commissions: commissionRows, payouts: payoutRows };
}
