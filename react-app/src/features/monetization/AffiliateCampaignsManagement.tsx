import { useState, type FormEvent } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { canUseWorkspaceAction } from '../workspaces/workspaceUiAccess';
import type { SupabaseClient } from '@supabase/supabase-js';
import { assertAffiliateWorkspaceScope } from './affiliateWorkspaceDataContract';

type Campaign = Database['public']['Tables']['affiliate_campaigns']['Row'];
type TrackingLink = Database['public']['Tables']['affiliate_tracking_links']['Row'];
type Offer = Pick<Database['public']['Tables']['affiliate_offers']['Row'], 'id' | 'name' | 'status'>;
type CampaignInput = Pick<Database['public']['Tables']['affiliate_campaigns']['Insert'], 'name' | 'channel' | 'source' | 'medium' | 'campaign_code' | 'landing_url' | 'tracking_template' | 'budget' | 'budget_currency' | 'start_date' | 'end_date' | 'status' | 'offer_id' | 'notes'>;
type LinkInput = Pick<Database['public']['Tables']['affiliate_tracking_links']['Insert'], 'label' | 'tracking_id' | 'destination_url' | 'tracking_url' | 'channel' | 'source' | 'medium' | 'campaign' | 'content' | 'term' | 'status' | 'campaign_id' | 'offer_id' | 'click_id_parameter' | 'notes'>;

const campaignStatuses = ['draft', 'planned', 'active', 'paused', 'completed', 'cancelled'] as const;
const linkStatuses = ['draft', 'active', 'paused', 'expired'] as const;
const blankCampaign: CampaignInput = { name: '', channel: '', source: null, medium: null, campaign_code: null, landing_url: null, tracking_template: null, budget: 0, budget_currency: 'USD', start_date: null, end_date: null, status: 'draft', offer_id: null, notes: null };
const blankLink: LinkInput = { label: '', tracking_id: '', destination_url: '', tracking_url: null, channel: null, source: null, medium: null, campaign: null, content: null, term: null, status: 'draft', campaign_id: null, offer_id: null, click_id_parameter: null, notes: null };

function nullable(value: string) { return value.trim() || null; }
function makeTrackingId() { return globalThis.crypto?.randomUUID?.().replaceAll('-', '').slice(0, 16) ?? Math.random().toString(36).slice(2, 18); }
function makeTrackingUrl(input: LinkInput) {
  const url = new URL(input.destination_url);
  const values: Array<[string, string | null | undefined]> = [
    ['utm_source', input.source], ['utm_medium', input.medium], ['utm_campaign', input.campaign],
    ['utm_content', input.content], ['utm_term', input.term]
  ];
  values.forEach(([key, value]) => { if (value?.trim()) url.searchParams.set(key, value.trim()); });
  return url.toString();
}
function errorMessage(error: unknown) { return error instanceof Error ? error.message : 'Не удалось сохранить запись. Проверьте поля и права доступа.'; }

function useRows<T>(table: 'affiliate_campaigns' | 'affiliate_tracking_links' | 'affiliate_offers', directionId: string) {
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

function CampaignsPanel({ directionId }: { directionId: string }) {
  const { user } = useAuth();
  const { enabled: workspaceMode, activeWorkspace, can } = useWorkspace();
  const canManage = canUseWorkspaceAction(workspaceMode, can, 'modules.configure');
  const workspaceId = activeWorkspace?.workspace_id ?? null;
  const queryClient = useQueryClient();
  const { data: campaigns = [], isLoading, isError } = useRows<Campaign>('affiliate_campaigns', directionId);
  const { data: offers = [] } = useRows<Offer>('affiliate_offers', directionId);
  const [editing, setEditing] = useState<Campaign | null>(null);
  const [form, setForm] = useState<CampaignInput>(blankCampaign);
  const [errorText, setErrorText] = useState('');
  const mutation = useMutation({
    mutationFn: async (values: CampaignInput) => {
      if (!user) throw new Error('Требуется авторизация.');
      if (!canManage) throw new Error('Недостаточно прав для управления монетизацией.');
      if (!canManage) throw new Error('Недостаточно прав для управления монетизацией.');
      assertAffiliateWorkspaceScope('affiliate_campaigns', workspaceMode, workspaceId, 'write');
      const payload = { ...values, direction_id: directionId, ...(workspaceMode && workspaceId ? { workspace_id: workspaceId } : {}), updated_at: new Date().toISOString() };
      let result;
      if (editing) {
        let updateQuery = (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_campaigns').update(payload).eq('id', editing.id).eq('direction_id', directionId);
        if (workspaceMode && workspaceId) updateQuery = updateQuery.eq('workspace_id', workspaceId);
        result = await updateQuery.select('id').single();
      } else {
        result = await (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_campaigns').insert({ ...payload, created_by: user.id }).select('id').single();
      }
      if (result.error) throw result.error;
      return result.data;
    },
    onSuccess: async () => { await queryClient.invalidateQueries({ queryKey: ['affiliate_campaigns', user?.id, directionId, workspaceId] }); setEditing(null); setForm(blankCampaign); setErrorText(''); }
  });
  function edit(item: Campaign) {
    setEditing(item);
    setForm({ name: item.name, channel: item.channel, source: item.source, medium: item.medium, campaign_code: item.campaign_code, landing_url: item.landing_url, tracking_template: item.tracking_template, budget: item.budget, budget_currency: item.budget_currency, start_date: item.start_date, end_date: item.end_date, status: item.status as CampaignInput['status'], offer_id: item.offer_id, notes: item.notes });
    setErrorText('');
  }
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!canManage) return;
    if (!form.name.trim() || !form.channel.trim()) { setErrorText('Укажите название кампании и канал.'); return; }
    if (Number(form.budget) < 0) { setErrorText('Бюджет не может быть отрицательным.'); return; }
    if (form.start_date && form.end_date && form.end_date < form.start_date) { setErrorText('Дата окончания не может быть раньше даты начала.'); return; }
    mutation.mutate({ ...form, name: form.name.trim(), channel: form.channel.trim() }, { onError: error => setErrorText(errorMessage(error)) });
  }
  return <section className="monetization-panel" aria-labelledby="campaigns-manage-title">
    <div className="monetization-heading"><h3 id="campaigns-manage-title">Рекламные кампании</h3><span>{isLoading ? 'Загрузка…' : campaigns.length + ' записей'}</span>{canManage && <button className="crm-action-button" type="button" onClick={() => { setEditing(null); setForm(blankCampaign); setErrorText(''); }}>Добавить</button>}</div>
    {isError && <p role="alert">Нет доступа к кампаниям выбранного направления или данные временно недоступны.</p>}
    <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Кампания</th><th>Канал</th><th>Бюджет</th><th>Период</th><th>Статус</th><th>Действие</th></tr></thead><tbody>
      {campaigns.map(item => <tr key={item.id}><td className="monetization-title">{item.name}</td><td>{item.channel}</td><td>{new Intl.NumberFormat('ru-RU', { maximumFractionDigits: 2 }).format(Number(item.budget))} {item.budget_currency}</td><td>{item.start_date ?? '—'} — {item.end_date ?? '—'}</td><td><span className="monetization-status">{item.status}</span></td><td>{canManage && {canManage && <button className="crm-text-button" type="button" onClick={() => edit(item)}>Изменить</button>}}</td></tr>)}
      {!isLoading && !isError && campaigns.length === 0 && <tr><td colSpan={6}>Пока нет кампаний.</td></tr>}
    </tbody></table></div>
    <div className="crm-form-card" hidden={!canManage}><h4>{editing ? 'Редактирование кампании' : 'Новая кампания'}</h4><form onSubmit={submit}>
      <label>Название *<input required value={form.name} onChange={e => setForm(v => ({ ...v, name: e.target.value }))}/></label>
      <label>Канал *<input required placeholder="telegram, youtube, vk…" value={form.channel} onChange={e => setForm(v => ({ ...v, channel: e.target.value }))}/></label>
      <label>Оффер<select value={form.offer_id ?? ''} onChange={e => setForm(v => ({ ...v, offer_id: e.target.value || null }))}><option value="">Не выбран</option>{offers.map(o => <option key={o.id} value={o.id}>{o.name} · {o.status}</option>)}</select></label>
      <label>Источник<input value={form.source ?? ''} onChange={e => setForm(v => ({ ...v, source: nullable(e.target.value) }))}/></label>
      <label>Канал UTM medium<input value={form.medium ?? ''} onChange={e => setForm(v => ({ ...v, medium: nullable(e.target.value) }))}/></label>
      <label>Код кампании<input value={form.campaign_code ?? ''} onChange={e => setForm(v => ({ ...v, campaign_code: nullable(e.target.value) }))}/></label>
      <label>Посадочная страница<input type="url" value={form.landing_url ?? ''} onChange={e => setForm(v => ({ ...v, landing_url: nullable(e.target.value) }))}/></label>
      <label>Бюджет<input type="number" min="0" step="0.01" value={form.budget ?? 0} onChange={e => setForm(v => ({ ...v, budget: Number(e.target.value) }))}/></label>
      <label>Валюта<input maxLength={3} value={form.budget_currency ?? 'USD'} onChange={e => setForm(v => ({ ...v, budget_currency: e.target.value.toUpperCase() }))}/></label>
      <label>Дата начала<input type="date" value={form.start_date ?? ''} onChange={e => setForm(v => ({ ...v, start_date: e.target.value || null }))}/></label>
      <label>Дата окончания<input type="date" value={form.end_date ?? ''} onChange={e => setForm(v => ({ ...v, end_date: e.target.value || null }))}/></label>
      <label>Статус<select value={form.status ?? 'draft'} onChange={e => setForm(v => ({ ...v, status: e.target.value }))}>{campaignStatuses.map(s => <option key={s} value={s}>{s}</option>)}</select></label>
      <label className="crm-form-wide">Шаблон отслеживания<input value={form.tracking_template ?? ''} onChange={e => setForm(v => ({ ...v, tracking_template: nullable(e.target.value) }))}/></label>
      <label className="crm-form-wide">Заметки<textarea rows={2} value={form.notes ?? ''} onChange={e => setForm(v => ({ ...v, notes: nullable(e.target.value) }))}/></label>
      {errorText && <p role="alert" className="crm-form-wide">{errorText}</p>}
      <div className="crm-form-actions"><button type="button" className="secondary-button" onClick={() => { setEditing(null); setForm(blankCampaign); setErrorText(''); }}>Сбросить</button><button type="submit" disabled={mutation.isPending}>{mutation.isPending ? 'Сохраняем…' : 'Сохранить кампанию'}</button></div>
    </form></div>
  </section>;
}

function TrackingLinksPanel({ directionId }: { directionId: string }) {
  const { user } = useAuth();
  const { enabled: workspaceMode, activeWorkspace, can } = useWorkspace();
  const canManage = canUseWorkspaceAction(workspaceMode, can, 'modules.configure');
  const workspaceId = activeWorkspace?.workspace_id ?? null;
  const queryClient = useQueryClient();
  const { data: links = [], isLoading, isError } = useRows<TrackingLink>('affiliate_tracking_links', directionId);
  const { data: campaigns = [] } = useRows<Campaign>('affiliate_campaigns', directionId);
  const { data: offers = [] } = useRows<Offer>('affiliate_offers', directionId);
  const [editing, setEditing] = useState<TrackingLink | null>(null);
  const [form, setForm] = useState<LinkInput>(blankLink);
  const [errorText, setErrorText] = useState('');
  const mutation = useMutation({
    mutationFn: async (values: LinkInput) => {
      if (!user) throw new Error('Требуется авторизация.');
      if (!canManage) throw new Error('Недостаточно прав для управления монетизацией.');
      assertAffiliateWorkspaceScope('affiliate_tracking_links', workspaceMode, workspaceId, 'write');
      const trackingUrl = makeTrackingUrl(values);
      const payload = { ...values, tracking_url: trackingUrl, direction_id: directionId, ...(workspaceMode && workspaceId ? { workspace_id: workspaceId } : {}), updated_at: new Date().toISOString() };
      let result;
      if (editing) {
        let updateQuery = (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_tracking_links').update(payload).eq('id', editing.id).eq('direction_id', directionId);
        if (workspaceMode && workspaceId) updateQuery = updateQuery.eq('workspace_id', workspaceId);
        result = await updateQuery.select('id').single();
      } else {
        result = await (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_tracking_links').insert({ ...payload, created_by: user.id }).select('id').single();
      }
      if (result.error) throw result.error;
      return result.data;
    },
    onSuccess: async () => { await queryClient.invalidateQueries({ queryKey: ['affiliate_tracking_links', user?.id, directionId, workspaceId] }); setEditing(null); setForm(blankLink); setErrorText(''); }
  });
  function edit(item: TrackingLink) {
    setEditing(item);
    setForm({ label: item.label, tracking_id: item.tracking_id, destination_url: item.destination_url, tracking_url: item.tracking_url, channel: item.channel, source: item.source, medium: item.medium, campaign: item.campaign, content: item.content, term: item.term, status: item.status as LinkInput['status'], campaign_id: item.campaign_id, offer_id: item.offer_id, click_id_parameter: item.click_id_parameter, notes: item.notes });
    setErrorText('');
  }
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!canManage) return;
    if (!form.label.trim()) { setErrorText('Укажите название ссылки.'); return; }
    if (!form.campaign_id) { setErrorText('Выберите кампанию для tracking-ссылки.'); return; }
    try {
      const url = new URL(form.destination_url);
      if (!['http:', 'https:'].includes(url.protocol)) throw new Error('Допускаются только HTTP и HTTPS URL.');
      if (form.click_id_parameter && !/^[A-Za-z0-9_.-]{1,40}$/.test(form.click_id_parameter)) throw new Error('Параметр click ID: 1–40 символов, латиница, цифры, точка, дефис или подчёркивание.');
      const values = { ...form, label: form.label.trim(), tracking_id: form.tracking_id.trim() || makeTrackingId() };
      const trackingUrl = makeTrackingUrl(values);
      setForm({ ...values, tracking_url: trackingUrl });
      mutation.mutate(values, { onError: error => setErrorText(errorMessage(error)) });
    } catch (error) { setErrorText(error instanceof Error ? error.message : 'Проверьте URL назначения.'); }
  }
  return <section className="monetization-panel" aria-labelledby="tracking-links-title">
    <div className="monetization-heading"><h3 id="tracking-links-title">Tracking-ссылки</h3><span>{isLoading ? 'Загрузка…' : links.length + ' записей'}</span>{canManage && <button className="crm-action-button" type="button" onClick={() => { setEditing(null); setForm({ ...blankLink, tracking_id: makeTrackingId() }); setErrorText(''); }}>Создать ссылку</button>}</div>
    {isError && <p role="alert">Нет доступа к tracking-ссылкам выбранного направления или данные временно недоступны.</p>}
    <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Метка</th><th>Назначение</th><th>Канал</th><th>Статус</th><th>Действие</th></tr></thead><tbody>
      {links.map(item => <tr key={item.id}><td className="monetization-title">{item.label}</td><td><a href={item.tracking_url ?? item.destination_url} target="_blank" rel="noreferrer">{item.tracking_url ? 'Открыть UTM-ссылку' : item.destination_url}</a></td><td>{item.channel || item.medium || '—'}</td><td><span className="monetization-status">{item.status}</span></td><td>{canManage && <button className="crm-text-button" type="button" onClick={() => edit(item)}>Изменить</button>}</td></tr>)}
      {!isLoading && !isError && links.length === 0 && <tr><td colSpan={5}>Пока нет tracking-ссылок.</td></tr>}
    </tbody></table></div>
    <div className="crm-form-card" hidden={!canManage}><h4>{editing ? 'Редактирование tracking-ссылки' : 'Новая tracking-ссылка'}</h4><form onSubmit={submit}>
      <label>Название *<input required value={form.label} onChange={e => setForm(v => ({ ...v, label: e.target.value }))}/></label>
      <label>Tracking ID<input value={form.tracking_id} onChange={e => setForm(v => ({ ...v, tracking_id: e.target.value }))}/></label>
      <label>URL назначения *<input required type="url" placeholder="https://example.com/page" value={form.destination_url} onChange={e => setForm(v => ({ ...v, destination_url: e.target.value }))}/></label>
      <label>Кампания *<select required value={form.campaign_id ?? ''} onChange={e => { const selected = campaigns.find(c => c.id === e.target.value); setForm(v => ({ ...v, campaign_id: e.target.value || null, campaign: selected?.campaign_code || selected?.name || v.campaign })); }}><option value="">Не выбрана</option>{campaigns.map(c => <option key={c.id} value={c.id}>{c.name}</option>)}</select></label>
      <label>Оффер<select value={form.offer_id ?? ''} onChange={e => setForm(v => ({ ...v, offer_id: e.target.value || null }))}><option value="">Не выбран</option>{offers.map(o => <option key={o.id} value={o.id}>{o.name}</option>)}</select></label>
      <label>Канал<input value={form.channel ?? ''} onChange={e => setForm(v => ({ ...v, channel: nullable(e.target.value) }))}/></label>
      <label>UTM source<input value={form.source ?? ''} onChange={e => setForm(v => ({ ...v, source: nullable(e.target.value) }))}/></label>
      <label>UTM medium<input value={form.medium ?? ''} onChange={e => setForm(v => ({ ...v, medium: nullable(e.target.value) }))}/></label>
      <label>UTM campaign<input value={form.campaign ?? ''} onChange={e => setForm(v => ({ ...v, campaign: nullable(e.target.value) }))}/></label>
      <label>UTM content<input value={form.content ?? ''} onChange={e => setForm(v => ({ ...v, content: nullable(e.target.value) }))}/></label>
      <label>UTM term<input value={form.term ?? ''} onChange={e => setForm(v => ({ ...v, term: nullable(e.target.value) }))}/></label>
      <label>Параметр click ID<input maxLength={40} placeholder="click_id" value={form.click_id_parameter ?? ''} onChange={e => setForm(v => ({ ...v, click_id_parameter: nullable(e.target.value) }))}/></label>
      <label>Статус<select value={form.status ?? 'draft'} onChange={e => setForm(v => ({ ...v, status: e.target.value }))}>{linkStatuses.map(s => <option key={s} value={s}>{s}</option>)}</select></label>
      <label className="crm-form-wide">Заметки<textarea rows={2} value={form.notes ?? ''} onChange={e => setForm(v => ({ ...v, notes: nullable(e.target.value) }))}/></label>
      {form.tracking_url && <p className="crm-form-wide"><strong>Предпросмотр UTM URL:</strong> <a href={form.tracking_url} target="_blank" rel="noreferrer">{form.tracking_url}</a></p>}
      {errorText && <p role="alert" className="crm-form-wide">{errorText}</p>}
      <div className="crm-form-actions"><button type="button" className="secondary-button" onClick={() => { setEditing(null); setForm(blankLink); setErrorText(''); }}>Сбросить</button><button type="submit" disabled={mutation.isPending}>{mutation.isPending ? 'Сохраняем…' : 'Сохранить ссылку'}</button></div>
    </form></div>
  </section>;
}

export default function AffiliateCampaignsManagement({ directionId }: { directionId: string }) {
  return <><CampaignsPanel directionId={directionId}/><TrackingLinksPanel directionId={directionId}/></>;
}
