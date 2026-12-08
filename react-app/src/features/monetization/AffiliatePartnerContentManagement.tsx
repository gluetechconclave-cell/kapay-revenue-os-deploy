import { useState, type FormEvent } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { canUseWorkspaceAction } from '../workspaces/workspaceUiAccess';
import type { SupabaseClient } from '@supabase/supabase-js';
import { assertAffiliateWorkspaceScope } from './affiliateWorkspaceDataContract';

type Application = Database['public']['Tables']['affiliate_applications']['Row'];
type ContentItem = Database['public']['Tables']['affiliate_content']['Row'];
type Network = Pick<Database['public']['Tables']['affiliate_networks']['Row'], 'id' | 'name' | 'status'>;
type Program = Pick<Database['public']['Tables']['affiliate_programs']['Row'], 'id' | 'program_name' | 'advertiser_name' | 'status'>;
type Campaign = Pick<Database['public']['Tables']['affiliate_campaigns']['Row'], 'id' | 'name' | 'status'>;
type Offer = Pick<Database['public']['Tables']['affiliate_offers']['Row'], 'id' | 'name' | 'status'>;

type ApplicationInput = Pick<Database['public']['Tables']['affiliate_applications']['Insert'],
  'network_id' | 'program_id' | 'status' | 'account_email' | 'signup_url' | 'dashboard_url' | 'application_id' |
  'submitted_at' | 'decision_at' | 'next_action' | 'next_action_owner' | 'next_check_at' |
  'decision_reason' | 'evidence_url' | 'notes' | 'business_name' | 'business_website' |
  'business_location_country' | 'business_description' | 'promotion_channels' | 'preferred_commission_structure'>;
type ContentInput = Pick<Database['public']['Tables']['affiliate_content']['Insert'],
  'title' | 'content_type' | 'channel' | 'target_keyword' | 'audience' | 'intent' | 'cta' |
  'canonical_url' | 'disclosure_required' | 'disclosure_checked' | 'status' | 'publish_at' |
  'published_at' | 'campaign_id' | 'offer_id' | 'notes'>;

const applicationStatuses = ['not_started', 'draft', 'owner_action_required', 'submitted', 'under_review', 'approved', 'rejected', 'changes_required', 'active', 'paused'] as const;
const contentStatuses = ['idea', 'brief', 'draft', 'review', 'scheduled', 'published', 'archived'] as const;
const contentTypes = ['article', 'landing_page', 'social_post', 'video', 'email', 'short_video', 'case_study', 'review', 'comparison', 'other'] as const;
const emptyApplication: ApplicationInput = { network_id: null, program_id: null, status: 'not_started', account_email: null, signup_url: null, dashboard_url: null, application_id: null, submitted_at: null, decision_at: null, next_action: null, next_action_owner: null, next_check_at: null, decision_reason: null, evidence_url: null, notes: null, business_name: null, business_website: null, business_location_country: null, business_description: null, promotion_channels: null, preferred_commission_structure: null };
const emptyContent: ContentInput = { title: '', content_type: 'article', channel: null, target_keyword: null, audience: null, intent: null, cta: null, canonical_url: null, disclosure_required: true, disclosure_checked: false, status: 'idea', publish_at: null, published_at: null, campaign_id: null, offer_id: null, notes: null };

function nullable(value: string) { return value.trim() || null; }
function toLocal(value: string | null | undefined) { return value ? new Date(value).toISOString().slice(0, 16) : ''; }
function toIso(value: string) { return value ? new Date(value).toISOString() : null; }
function message(error: unknown) { return error instanceof Error ? error.message : 'Не удалось сохранить запись. Проверьте поля и права доступа.'; }

function useRows<T>(table: 'affiliate_applications' | 'affiliate_content' | 'affiliate_networks' | 'affiliate_programs' | 'affiliate_campaigns' | 'affiliate_offers', directionId: string) {
  const { user } = useAuth();
  const { enabled: workspaceMode, activeWorkspace } = useWorkspace();
  const workspaceId = activeWorkspace?.workspace_id ?? null;
  return useQuery({
    queryKey: [table, user?.id, directionId, workspaceId],
    enabled: Boolean(user && directionId && (!workspaceMode || workspaceId)),
    queryFn: async (): Promise<T[]> => {
      assertAffiliateWorkspaceScope(table, workspaceMode, workspaceId);
      let query = (getSupabaseClient() as unknown as SupabaseClient).from(table).select('*').eq('direction_id', directionId);
      if (workspaceMode && workspaceId) query = query.eq('workspace_id', workspaceId);
      const { data, error } = await query.order('updated_at', { ascending: false });
      if (error) throw error;
      return (data ?? []) as T[];
    }
  });
}

function ApplicationsPanel({ directionId }: { directionId: string }) {
  const { user } = useAuth();
  const { enabled: workspaceMode, activeWorkspace, can } = useWorkspace();
  const canManage = canUseWorkspaceAction(workspaceMode, can, 'modules.configure');
  const workspaceId = activeWorkspace?.workspace_id ?? null;
  const qc = useQueryClient();
  const { data: rows = [], isLoading, isError } = useRows<Application>('affiliate_applications', directionId);
  const { data: networks = [] } = useRows<Network>('affiliate_networks', directionId);
  const { data: programs = [] } = useRows<Program>('affiliate_programs', directionId);
  const [editing, setEditing] = useState<Application | null>(null);
  const [targetType, setTargetType] = useState<'network' | 'program'>('network');
  const [targetId, setTargetId] = useState('');
  const [form, setForm] = useState<ApplicationInput>(emptyApplication);
  const [errorText, setErrorText] = useState('');
  const mutation = useMutation({
    mutationFn: async (values: ApplicationInput) => {
      if (!user) throw new Error('Требуется авторизация.');
      if (!canManage) throw new Error('Недостаточно прав для управления монетизацией.');
      if (!canManage) throw new Error('Недостаточно прав для управления монетизацией.');
      assertAffiliateWorkspaceScope('affiliate_applications', workspaceMode, workspaceId, 'write');
      const payload = { ...values, direction_id: directionId, ...(workspaceMode && workspaceId ? { workspace_id: workspaceId } : {}), updated_at: new Date().toISOString() };
      let result;
      if (editing) {
        let updateQuery = (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_applications').update(payload).eq('id', editing.id).eq('direction_id', directionId);
        if (workspaceMode && workspaceId) updateQuery = updateQuery.eq('workspace_id', workspaceId);
        result = await updateQuery.select('id').single();
      } else {
        result = await (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_applications').insert({ ...payload, created_by: user.id }).select('id').single();
      }
      if (result.error) throw result.error;
      return result.data;
    },
    onSuccess: async () => { await qc.invalidateQueries({ queryKey: ['affiliate_applications', user?.id, directionId, workspaceId] }); setEditing(null); setForm(emptyApplication); setTargetId(''); setErrorText(''); }
  });
  function startEdit(row: Application) {
    setEditing(row);
    const type = row.network_id ? 'network' : 'program';
    setTargetType(type);
    setTargetId(row.network_id ?? row.program_id ?? '');
    setForm({ network_id: row.network_id, program_id: row.program_id, status: row.status, account_email: row.account_email, signup_url: row.signup_url, dashboard_url: row.dashboard_url, application_id: row.application_id, submitted_at: row.submitted_at, decision_at: row.decision_at, next_action: row.next_action, next_action_owner: row.next_action_owner, next_check_at: row.next_check_at, decision_reason: row.decision_reason, evidence_url: row.evidence_url, notes: row.notes, business_name: row.business_name, business_website: row.business_website, business_location_country: row.business_location_country, business_description: row.business_description, promotion_channels: row.promotion_channels, preferred_commission_structure: row.preferred_commission_structure });
    setErrorText('');
  }
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!canManage) return;
    if (!targetId) { setErrorText('Выберите партнёрскую сеть или программу.'); return; }
    const values: ApplicationInput = { ...form, network_id: targetType === 'network' ? targetId : null, program_id: targetType === 'program' ? targetId : null };
    mutation.mutate(values, { onError: error => setErrorText(message(error)) });
  }
  return <section className="monetization-panel" aria-labelledby="applications-title">
    <div className="monetization-heading"><h3 id="applications-title">Партнёрские заявки</h3><span>{isLoading ? 'Загрузка…' : rows.length + ' записей'}</span>{canManage && <button className="crm-action-button" type="button" onClick={() => { setEditing(null); setForm(emptyApplication); setTargetId(''); setTargetType('network'); setErrorText(''); }}>Добавить заявку</button>}</div>
    {isError && <p role="alert">Не удалось загрузить заявки или отсутствует доступ к направлению.</p>}
    <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Партнёр</th><th>Тип</th><th>Email</th><th>Статус</th><th>Следующее действие</th><th></th></tr></thead><tbody>
      {rows.map(row => <tr key={row.id}><td className="monetization-title">{row.business_name || (row.network_id ? networks.find(n => n.id === row.network_id)?.name : programs.find(p => p.id === row.program_id)?.program_name) || 'Партнёр'}</td><td>{row.network_id ? 'Сеть' : 'Программа'}</td><td>{row.account_email || '—'}</td><td><span className="monetization-status">{row.status}</span></td><td>{row.next_action || '—'}</td><td>{canManage && {canManage && <button className="crm-text-button" type="button" onClick={() => startEdit(row)}>Изменить</button>}}</td></tr>)}
      {!isLoading && !isError && rows.length === 0 && <tr><td colSpan={6}>Пока нет партнёрских заявок.</td></tr>}
    </tbody></table></div>
    <div className="crm-form-card" hidden={!canManage}><h4>{editing ? 'Редактирование заявки' : 'Новая партнёрская заявка'}</h4><form onSubmit={submit}>
      <label>Тип партнёра<select value={targetType} onChange={e => { setTargetType(e.target.value as 'network' | 'program'); setTargetId(''); }}><option value="network">Партнёрская сеть</option><option value="program">Партнёрская программа</option></select></label>
      <label>Сеть / программа *<select required value={targetId} onChange={e => setTargetId(e.target.value)}><option value="">Выберите…</option>{targetType === 'network' ? networks.map(n => <option key={n.id} value={n.id}>{n.name} · {n.status}</option>) : programs.map(p => <option key={p.id} value={p.id}>{p.program_name} · {p.advertiser_name}</option>)}</select></label>
      <label>Название компании<input value={form.business_name ?? ''} onChange={e => setForm(v => ({ ...v, business_name: nullable(e.target.value) }))}/></label>
      <label>Email аккаунта<input type="email" value={form.account_email ?? ''} onChange={e => setForm(v => ({ ...v, account_email: nullable(e.target.value) }))}/></label>
      <label>Сайт компании<input type="url" value={form.business_website ?? ''} onChange={e => setForm(v => ({ ...v, business_website: nullable(e.target.value) }))}/></label>
      <label>Страна<input value={form.business_location_country ?? ''} onChange={e => setForm(v => ({ ...v, business_location_country: nullable(e.target.value) }))}/></label>
      <label>Ссылка регистрации<input type="url" value={form.signup_url ?? ''} onChange={e => setForm(v => ({ ...v, signup_url: nullable(e.target.value) }))}/></label>
      <label>Личный кабинет<input type="url" value={form.dashboard_url ?? ''} onChange={e => setForm(v => ({ ...v, dashboard_url: nullable(e.target.value) }))}/></label>
      <label>ID заявки<input value={form.application_id ?? ''} onChange={e => setForm(v => ({ ...v, application_id: nullable(e.target.value) }))}/></label>
      <label>Статус<select value={form.status ?? 'not_started'} onChange={e => setForm(v => ({ ...v, status: e.target.value }))}>{applicationStatuses.map(s => <option key={s} value={s}>{s}</option>)}</select></label>
      <label>Дата отправки<input type="datetime-local" value={toLocal(form.submitted_at)} onChange={e => setForm(v => ({ ...v, submitted_at: toIso(e.target.value) }))}/></label>
      <label>Дата решения<input type="datetime-local" value={toLocal(form.decision_at)} onChange={e => setForm(v => ({ ...v, decision_at: toIso(e.target.value) }))}/></label>
      <label>Следующее действие<input value={form.next_action ?? ''} onChange={e => setForm(v => ({ ...v, next_action: nullable(e.target.value) }))}/></label>
      <label>Ответственный<select value={form.next_action_owner ?? ''} onChange={e => setForm(v => ({ ...v, next_action_owner: (e.target.value || null) as ApplicationInput['next_action_owner'] }))}><option value="">Не назначен</option><option value="owner">Владелец</option><option value="agent">Агент</option><option value="provider">Партнёр</option></select></label>
      <label>Следующая проверка<input type="datetime-local" value={toLocal(form.next_check_at)} onChange={e => setForm(v => ({ ...v, next_check_at: toIso(e.target.value) }))}/></label>
      <label>Доказательство / переписка<input type="url" value={form.evidence_url ?? ''} onChange={e => setForm(v => ({ ...v, evidence_url: nullable(e.target.value) }))}/></label>
      <label className="crm-form-wide">Причина решения<textarea rows={2} value={form.decision_reason ?? ''} onChange={e => setForm(v => ({ ...v, decision_reason: nullable(e.target.value) }))}/></label>
      <label className="crm-form-wide">Описание бизнеса<textarea rows={2} value={form.business_description ?? ''} onChange={e => setForm(v => ({ ...v, business_description: nullable(e.target.value) }))}/></label>
      <label className="crm-form-wide">Каналы продвижения<textarea rows={2} value={form.promotion_channels ?? ''} onChange={e => setForm(v => ({ ...v, promotion_channels: nullable(e.target.value) }))}/></label>
      <label className="crm-form-wide">Предпочтительная модель комиссии<input value={form.preferred_commission_structure ?? ''} onChange={e => setForm(v => ({ ...v, preferred_commission_structure: nullable(e.target.value) }))}/></label>
      <label className="crm-form-wide">Заметки<textarea rows={2} value={form.notes ?? ''} onChange={e => setForm(v => ({ ...v, notes: nullable(e.target.value) }))}/></label>
      {errorText && <p role="alert" className="crm-form-wide">{errorText}</p>}
      <div className="crm-form-actions"><button type="button" className="secondary-button" onClick={() => { setEditing(null); setForm(emptyApplication); setTargetId(''); setErrorText(''); }}>Сбросить</button><button type="submit" disabled={mutation.isPending}>{mutation.isPending ? 'Сохраняем…' : 'Сохранить заявку'}</button></div>
    </form></div>
  </section>;
}

function ContentPanel({ directionId }: { directionId: string }) {
  const { user } = useAuth();
  const { enabled: workspaceMode, activeWorkspace, can } = useWorkspace();
  const canManage = canUseWorkspaceAction(workspaceMode, can, 'modules.configure');
  const workspaceId = activeWorkspace?.workspace_id ?? null;
  const qc = useQueryClient();
  const { data: rows = [], isLoading, isError } = useRows<ContentItem>('affiliate_content', directionId);
  const { data: campaigns = [] } = useRows<Campaign>('affiliate_campaigns', directionId);
  const { data: offers = [] } = useRows<Offer>('affiliate_offers', directionId);
  const [editing, setEditing] = useState<ContentItem | null>(null);
  const [form, setForm] = useState<ContentInput>(emptyContent);
  const [errorText, setErrorText] = useState('');
  const mutation = useMutation({
    mutationFn: async (values: ContentInput) => {
      if (!user) throw new Error('Требуется авторизация.');
      if (!canManage) throw new Error('Недостаточно прав для управления монетизацией.');
      assertAffiliateWorkspaceScope('affiliate_content', workspaceMode, workspaceId, 'write');
      const payload = { ...values, direction_id: directionId, ...(workspaceMode && workspaceId ? { workspace_id: workspaceId } : {}), updated_at: new Date().toISOString() };
      let result;
      if (editing) {
        let updateQuery = (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_content').update(payload).eq('id', editing.id).eq('direction_id', directionId);
        if (workspaceMode && workspaceId) updateQuery = updateQuery.eq('workspace_id', workspaceId);
        result = await updateQuery.select('id').single();
      } else {
        result = await (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_content').insert({ ...payload, created_by: user.id }).select('id').single();
      }
      if (result.error) throw result.error;
      return result.data;
    },
    onSuccess: async () => { await qc.invalidateQueries({ queryKey: ['affiliate_content', user?.id, directionId, workspaceId] }); setEditing(null); setForm(emptyContent); setErrorText(''); }
  });
  function startEdit(row: ContentItem) {
    setEditing(row);
    setForm({ title: row.title, content_type: row.content_type, channel: row.channel, target_keyword: row.target_keyword, audience: row.audience, intent: row.intent, cta: row.cta, canonical_url: row.canonical_url, disclosure_required: row.disclosure_required, disclosure_checked: row.disclosure_checked, status: row.status, publish_at: row.publish_at, published_at: row.published_at, campaign_id: row.campaign_id, offer_id: row.offer_id, notes: row.notes });
    setErrorText('');
  }
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!canManage) return;
    if (!form.title.trim()) { setErrorText('Укажите название материала.'); return; }
    if (form.canonical_url) { try { const url = new URL(form.canonical_url); if (!['http:', 'https:'].includes(url.protocol)) throw new Error(); } catch { setErrorText('Укажите корректный HTTP/HTTPS URL.'); return; } }
    if (form.disclosure_required && !form.disclosure_checked && form.status === 'published') { setErrorText('Перед публикацией отметьте, что рекламное раскрытие проверено.'); return; }
    mutation.mutate({ ...form, title: form.title.trim() }, { onError: error => setErrorText(message(error)) });
  }
  return <section className="monetization-panel" aria-labelledby="affiliate-content-title">
    <div className="monetization-heading"><h3 id="affiliate-content-title">Affiliate-контент</h3><span>{isLoading ? 'Загрузка…' : rows.length + ' материалов'}</span>{canManage && <button className="crm-action-button" type="button" onClick={() => { setEditing(null); setForm(emptyContent); setErrorText(''); }}>Добавить материал</button>}</div>
    {isError && <p role="alert">Не удалось загрузить контент или отсутствует доступ к направлению.</p>}
    <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Материал</th><th>Формат</th><th>Канал</th><th>Статус</th><th>Публикация</th><th></th></tr></thead><tbody>
      {rows.map(row => <tr key={row.id}><td className="monetization-title">{row.title}</td><td>{row.content_type}</td><td>{row.channel || '—'}</td><td><span className="monetization-status">{row.status}</span></td><td>{row.publish_at ? new Date(row.publish_at).toLocaleString('ru-RU') : '—'}</td><td>{canManage && <button className="crm-text-button" type="button" onClick={() => startEdit(row)}>Изменить</button>}</td></tr>)}
      {!isLoading && !isError && rows.length === 0 && <tr><td colSpan={6}>Пока нет материалов.</td></tr>}
    </tbody></table></div>
    <div className="crm-form-card" hidden={!canManage}><h4>{editing ? 'Редактирование материала' : 'Новый affiliate-материал'}</h4><form onSubmit={submit}>
      <label>Название *<input required value={form.title} onChange={e => setForm(v => ({ ...v, title: e.target.value }))}/></label>
      <label>Тип контента<select value={form.content_type} onChange={e => setForm(v => ({ ...v, content_type: e.target.value }))}>{contentTypes.map(s => <option key={s} value={s}>{s}</option>)}</select></label>
      <label>Канал<input placeholder="Telegram, YouTube, VK…" value={form.channel ?? ''} onChange={e => setForm(v => ({ ...v, channel: nullable(e.target.value) }))}/></label>
      <label>Статус<select value={form.status} onChange={e => setForm(v => ({ ...v, status: e.target.value }))}>{contentStatuses.map(s => <option key={s} value={s}>{s}</option>)}</select></label>
      <label>Кампания<select value={form.campaign_id ?? ''} onChange={e => setForm(v => ({ ...v, campaign_id: e.target.value || null }))}><option value="">Не выбрана</option>{campaigns.map(c => <option key={c.id} value={c.id}>{c.name}</option>)}</select></label>
      <label>Оффер<select value={form.offer_id ?? ''} onChange={e => setForm(v => ({ ...v, offer_id: e.target.value || null }))}><option value="">Не выбран</option>{offers.map(o => <option key={o.id} value={o.id}>{o.name}</option>)}</select></label>
      <label>Ключевое слово<input value={form.target_keyword ?? ''} onChange={e => setForm(v => ({ ...v, target_keyword: nullable(e.target.value) }))}/></label>
      <label>Аудитория<input value={form.audience ?? ''} onChange={e => setForm(v => ({ ...v, audience: nullable(e.target.value) }))}/></label>
      <label>Интент<input value={form.intent ?? ''} onChange={e => setForm(v => ({ ...v, intent: nullable(e.target.value) }))}/></label>
      <label>CTA<input value={form.cta ?? ''} onChange={e => setForm(v => ({ ...v, cta: nullable(e.target.value) }))}/></label>
      <label>Canonical URL<input type="url" value={form.canonical_url ?? ''} onChange={e => setForm(v => ({ ...v, canonical_url: nullable(e.target.value) }))}/></label>
      <label>План публикации<input type="datetime-local" value={toLocal(form.publish_at)} onChange={e => setForm(v => ({ ...v, publish_at: toIso(e.target.value) }))}/></label>
      <label>Фактическая публикация<input type="datetime-local" value={toLocal(form.published_at)} onChange={e => setForm(v => ({ ...v, published_at: toIso(e.target.value) }))}/></label>
      <label className="crm-checkbox"><input type="checkbox" checked={form.disclosure_required} onChange={e => setForm(v => ({ ...v, disclosure_required: e.target.checked }))}/> Требуется рекламное раскрытие</label>
      <label className="crm-checkbox"><input type="checkbox" checked={form.disclosure_checked} onChange={e => setForm(v => ({ ...v, disclosure_checked: e.target.checked }))}/> Проверка раскрытия выполнена</label>
      <label className="crm-form-wide">Заметки<textarea rows={2} value={form.notes ?? ''} onChange={e => setForm(v => ({ ...v, notes: nullable(e.target.value) }))}/></label>
      {errorText && <p role="alert" className="crm-form-wide">{errorText}</p>}
      <div className="crm-form-actions"><button type="button" className="secondary-button" onClick={() => { setEditing(null); setForm(emptyContent); setErrorText(''); }}>Сбросить</button><button type="submit" disabled={mutation.isPending}>{mutation.isPending ? 'Сохраняем…' : 'Сохранить материал'}</button></div>
    </form></div>
  </section>;
}

export default function AffiliatePartnerContentManagement({ directionId }: { directionId: string }) {
  return <><ApplicationsPanel directionId={directionId}/><ContentPanel directionId={directionId}/></>;
}
