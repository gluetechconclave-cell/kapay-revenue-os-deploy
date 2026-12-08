import type { SupabaseClient } from '@supabase/supabase-js';
import { getSupabaseClient } from '../../integrations/supabase/client';

export const AUDIT_DOMAINS = ['operations', 'finance', 'security'] as const;
export type AuditDomain = (typeof AUDIT_DOMAINS)[number];

export type WorkspaceAuditEvent = {
  id: string;
  workspace_id: string;
  event_domain: AuditDomain;
  event_type: string;
  entity_table: string;
  entity_id: string | null;
  status_before: string | null;
  status_after: string | null;
  role_before: string | null;
  role_after: string | null;
  amount_before: number | null;
  amount_after: number | null;
  currency: string | null;
  created_at: string;
};

export const AUDIT_EVENT_LABELS: Record<string, string> = {
  'account.created': 'Создан аккаунт',
  'account.updated': 'Изменён аккаунт',
  'contact.created': 'Создан контакт',
  'contact.updated': 'Изменён контакт',
  'lead.created': 'Создан лид',
  'lead.updated': 'Изменён лид',
  'opportunity.created': 'Создана сделка',
  'opportunity.updated': 'Изменена сделка',
  'task.created': 'Создана задача',
  'task.updated': 'Изменена задача',
  'activity.created': 'Создано действие',
  'activity.updated': 'Изменено действие',
  'delivery_project.created': 'Создан проект',
  'delivery_project.updated': 'Изменён проект',
  'touchpoint.created': 'Создана точка контакта',
  'affiliate_campaign.created': 'Создана партнёрская кампания',
  'affiliate_campaign.updated': 'Изменена партнёрская кампания',
  'affiliate_conversion.recorded': 'Зафиксирована конверсия',
  'commission.status_changed': 'Изменён статус комиссии',
  'payout.status_changed': 'Изменён статус выплаты',
  'expense.status_changed': 'Изменён статус расхода',
  'member.invited': 'Создано приглашение участнику',
  'member.invitation_revoked': 'Приглашение отозвано',
  'member.activated': 'Участник активирован',
  'member.role_changed': 'Изменена роль участника',
  'member.suspended': 'Доступ участника приостановлен',
  'member.reactivated': 'Доступ участника восстановлен',
  'data.exported': 'Экспортированы данные'
};

export function visibleAuditDomains(can: (permission: 'audit.operations.read' | 'audit.finance.read' | 'audit.security.read') => boolean): AuditDomain[] {
  return AUDIT_DOMAINS.filter((domain) => can(
    domain === 'operations' ? 'audit.operations.read'
      : domain === 'finance' ? 'audit.finance.read'
      : 'audit.security.read'
  ));
}

export async function listWorkspaceAuditEvents(
  workspaceId: string,
  domains: readonly AuditDomain[],
  selectedDomain: AuditDomain | 'all',
  page: number
): Promise<WorkspaceAuditEvent[]> {
  if (!workspaceId || domains.length === 0 || !Number.isInteger(page) || page < 0) {
    throw new Error('workspace_audit_unavailable');
  }
  if (selectedDomain !== 'all' && !domains.includes(selectedDomain)) {
    throw new Error('workspace_audit_unavailable');
  }
  const allowed = selectedDomain === 'all' ? [...domains] : [selectedDomain];
  const client = getSupabaseClient() as unknown as SupabaseClient;
  const from = page * 100;
  const { data, error } = await client
    .from('workspace_audit_events')
    .select('id,workspace_id,event_domain,event_type,entity_table,entity_id,status_before,status_after,role_before,role_after,amount_before,amount_after,currency,created_at')
    .eq('workspace_id', workspaceId)
    .in('event_domain', allowed)
    .order('created_at', { ascending: false })
    .order('id', { ascending: false })
    .range(from, from + 99);
  if (error) throw error;
  return (data ?? []) as WorkspaceAuditEvent[];
}
