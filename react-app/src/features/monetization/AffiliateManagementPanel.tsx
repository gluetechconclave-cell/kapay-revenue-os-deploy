import { useState, type FormEvent } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { getSupabaseClient } from '../../integrations/supabase/client';
import type { Database } from '../../integrations/supabase/database.types';
import { useAuth } from '../auth/AuthProvider';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { canUseWorkspaceAction } from '../workspaces/workspaceUiAccess';
import type { SupabaseClient } from '@supabase/supabase-js';

type Advertiser = Database['public']['Tables']['affiliate_advertisers']['Row'];
type Offer = Database['public']['Tables']['affiliate_offers']['Row'];
type AdvertiserInput = Pick<Database['public']['Tables']['affiliate_advertisers']['Insert'], 'name' | 'website' | 'country' | 'industry' | 'contact_name' | 'contact_email' | 'status' | 'source_url' | 'notes'>;
type OfferInput = Pick<Database['public']['Tables']['affiliate_offers']['Insert'], 'name' | 'category' | 'commission_type' | 'commission_value' | 'commission_currency' | 'status' | 'source_url' | 'landing_url' | 'affiliate_url' | 'cookie_days' | 'notes'>;

const advertiserStatuses = ['research', 'contacted', 'approved', 'active', 'paused', 'blocked'] as const;
const offerStatuses = ['research', 'approved', 'active', 'paused', 'rejected', 'archived'] as const;
const commissionTypes = ['unknown', 'cpa', 'cpl', 'revshare', 'recurring', 'hybrid', 'flat'] as const;

const emptyAdvertiser: AdvertiserInput = { name: '', website: null, country: null, industry: null, contact_name: null, contact_email: null, status: 'research', source_url: null, notes: null };
const emptyOffer: OfferInput = { name: '', category: null, commission_type: 'unknown', commission_value: null, commission_currency: 'USD', status: 'research', source_url: null, landing_url: null, affiliate_url: null, cookie_days: null, notes: null };

function safeError(error: unknown) {
  return error instanceof Error ? error.message : 'Не удалось сохранить запись. Проверьте права доступа и заполненные поля.';
}

function useRegistryRows<T>(table: 'affiliate_advertisers' | 'affiliate_offers', directionId: string) {
  const { user } = useAuth();
  const { enabled: workspaceMode, activeWorkspace } = useWorkspace();
  const workspaceId = activeWorkspace?.workspace_id ?? null;
  return useQuery({
    queryKey: [table, user?.id, directionId, workspaceId],
    enabled: Boolean(user && directionId && (!workspaceMode || workspaceId)),
    queryFn: async (): Promise<T[]> => {
      if (workspaceMode && !workspaceId) throw new Error('Не выбрана активная рабочая область.');
      let query = (getSupabaseClient() as unknown as SupabaseClient).from(table).select('*').eq('direction_id', directionId);
      if (workspaceMode && workspaceId) query = query.eq('workspace_id', workspaceId);
      const { data, error } = await query.order('updated_at', { ascending: false });
      if (error) throw error;
      return (data ?? []) as T[];
    }
  });
}

function AdvertisersPanel({ directionId }: { directionId: string }) {
  const { user } = useAuth();
  const { enabled: workspaceMode, activeWorkspace, can } = useWorkspace();
  const canManage = canUseWorkspaceAction(workspaceMode, can, 'modules.configure');
  const workspaceId = activeWorkspace?.workspace_id ?? null;
  const client = useQueryClient();
  const { data = [], isLoading, isError } = useRegistryRows<Advertiser>('affiliate_advertisers', directionId);
  const [editing, setEditing] = useState<Advertiser | null>(null);
  const [form, setForm] = useState<AdvertiserInput>(emptyAdvertiser);
  const [errorText, setErrorText] = useState('');
  const mutation = useMutation({
    mutationFn: async (values: AdvertiserInput) => {
      if (!user) throw new Error('Требуется авторизация.');
      if (!canManage) throw new Error('Недостаточно прав для управления монетизацией.');
      if (!canManage) throw new Error('Недостаточно прав для управления монетизацией.');
      if (workspaceMode && !workspaceId) throw new Error('Не выбрана активная рабочая область.');
      const payload = { ...values, direction_id: directionId, ...(workspaceMode && workspaceId ? { workspace_id: workspaceId } : {}), updated_at: new Date().toISOString() };
      let result;
      if (editing) {
        let updateQuery = (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_advertisers').update(payload).eq('id', editing.id).eq('direction_id', directionId);
        if (workspaceMode && workspaceId) updateQuery = updateQuery.eq('workspace_id', workspaceId);
        result = await updateQuery.select('id').single();
      } else {
        result = await (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_advertisers').insert({ ...payload, created_by: user.id }).select('id').single();
      }
      if (result.error) throw result.error;
      return result.data;
    },
    onSuccess: async () => { await client.invalidateQueries({ queryKey: ['affiliate_advertisers', user?.id, directionId, workspaceId] }); setEditing(null); setForm(emptyAdvertiser); setErrorText(''); }
  });
  function startEdit(item: Advertiser) {
    setEditing(item);
    setForm({ name: item.name, website: item.website, country: item.country, industry: item.industry, contact_name: item.contact_name, contact_email: item.contact_email, status: item.status as AdvertiserInput['status'], source_url: item.source_url, notes: item.notes });
    setErrorText('');
  }
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!form.name.trim()) { setErrorText('Укажите название рекламодателя.'); return; }
    mutation.mutate({ ...form, name: form.name.trim() }, { onError: (error) => setErrorText(safeError(error)) });
  }
  return <section className="monetization-panel" aria-labelledby="advertisers-title">
    <div className="monetization-heading"><h3 id="advertisers-title">Рекламодатели</h3><span>{isLoading ? 'Загрузка…' : data.length + ' записей'}</span>{canManage && <button className="crm-action-button" type="button" onClick={() => { setEditing(null); setForm(emptyAdvertiser); setErrorText(''); }}>Добавить</button>}</div>
    {isError && <p role="alert">Нет доступа к рекламодателям или данные временно недоступны.</p>}
    <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Компания</th><th>Отрасль</th><th>Страна</th><th>Контакт</th><th>Статус</th><th>Действие</th></tr></thead><tbody>
      {data.map(item => <tr key={item.id}><td className="monetization-title">{item.name}</td><td>{item.industry || '—'}</td><td>{item.country || '—'}</td><td>{item.contact_name || item.contact_email || '—'}</td><td>{item.status}</td><td>{canManage && {canManage && <button className="crm-text-button" type="button" onClick={() => startEdit(item)}>Изменить</button>}}</td></tr>)}
      {!isLoading && !isError && data.length === 0 && <tr><td colSpan={6}>Пока нет рекламодателей.</td></tr>}
    </tbody></table></div>
    <div className="crm-form-card" hidden={!canManage}><h4>{editing ? 'Редактирование рекламодателя' : 'Новый рекламодатель'}</h4><form onSubmit={submit}>
      <label>Название *<input required value={form.name} onChange={e => setForm(v => ({ ...v, name: e.target.value }))}/></label>
      <label>Сайт<input type="url" value={form.website ?? ''} onChange={e => setForm(v => ({ ...v, website: e.target.value || null }))}/></label>
      <label>Отрасль<input value={form.industry ?? ''} onChange={e => setForm(v => ({ ...v, industry: e.target.value || null }))}/></label>
      <label>Страна<input value={form.country ?? ''} onChange={e => setForm(v => ({ ...v, country: e.target.value || null }))}/></label>
      <label>Контактное лицо<input value={form.contact_name ?? ''} onChange={e => setForm(v => ({ ...v, contact_name: e.target.value || null }))}/></label>
      <label>Email<input type="email" value={form.contact_email ?? ''} onChange={e => setForm(v => ({ ...v, contact_email: e.target.value || null }))}/></label>
      <label>Статус<select value={form.status ?? 'research'} onChange={e => setForm(v => ({ ...v, status: e.target.value }))}>{advertiserStatuses.map(s => <option key={s} value={s}>{s}</option>)}</select></label>
      <label>Источник<input type="url" value={form.source_url ?? ''} onChange={e => setForm(v => ({ ...v, source_url: e.target.value || null }))}/></label>
      <label className="crm-form-wide">Заметки<textarea rows={2} value={form.notes ?? ''} onChange={e => setForm(v => ({ ...v, notes: e.target.value || null }))}/></label>
      {errorText && <p role="alert" className="crm-form-wide">{errorText}</p>}
      <div className="crm-form-actions"><button type="button" className="secondary-button" onClick={() => { setEditing(null); setForm(emptyAdvertiser); setErrorText(''); }}>Сбросить</button><button type="submit" disabled={mutation.isPending}>{mutation.isPending ? 'Сохраняем…' : 'Сохранить'}</button></div>
    </form></div>
  </section>;
}

function OffersManagementPanel({ directionId }: { directionId: string }) {
  const { user } = useAuth();
  const { enabled: workspaceMode, activeWorkspace, can } = useWorkspace();
  const canManage = canUseWorkspaceAction(workspaceMode, can, 'modules.configure');
  const workspaceId = activeWorkspace?.workspace_id ?? null;
  const client = useQueryClient();
  const { data = [], isLoading, isError } = useRegistryRows<Offer>('affiliate_offers', directionId);
  const [editing, setEditing] = useState<Offer | null>(null);
  const [form, setForm] = useState<OfferInput>(emptyOffer);
  const [errorText, setErrorText] = useState('');
  const mutation = useMutation({
    mutationFn: async (values: OfferInput) => {
      if (!user) throw new Error('Требуется авторизация.');
      if (!canManage) throw new Error('Недостаточно прав для управления монетизацией.');
      if (workspaceMode && !workspaceId) throw new Error('Не выбрана активная рабочая область.');
      const payload = { ...values, direction_id: directionId, ...(workspaceMode && workspaceId ? { workspace_id: workspaceId } : {}), updated_at: new Date().toISOString() };
      let result;
      if (editing) {
        let updateQuery = (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_offers').update(payload).eq('id', editing.id).eq('direction_id', directionId);
        if (workspaceMode && workspaceId) updateQuery = updateQuery.eq('workspace_id', workspaceId);
        result = await updateQuery.select('id').single();
      } else {
        result = await (getSupabaseClient() as unknown as SupabaseClient).from('affiliate_offers').insert({ ...payload, created_by: user.id }).select('id').single();
      }
      if (result.error) throw result.error;
      return result.data;
    },
    onSuccess: async () => { await client.invalidateQueries({ queryKey: ['affiliate_offers', user?.id, directionId, workspaceId] }); setEditing(null); setForm(emptyOffer); setErrorText(''); }
  });
  function startEdit(item: Offer) {
    setEditing(item);
    setForm({ name: item.name, category: item.category, commission_type: item.commission_type as OfferInput['commission_type'], commission_value: item.commission_value, commission_currency: item.commission_currency, status: item.status as OfferInput['status'], source_url: item.source_url, landing_url: item.landing_url, affiliate_url: item.affiliate_url, cookie_days: item.cookie_days, notes: item.notes });
    setErrorText('');
  }
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!form.name.trim()) { setErrorText('Укажите название оффера.'); return; }
    if (form.commission_value !== null && Number(form.commission_value) < 0) { setErrorText('Комиссия не может быть отрицательной.'); return; }
    if (form.cookie_days !== null && Number(form.cookie_days) < 0) { setErrorText('Срок cookie не может быть отрицательным.'); return; }
    mutation.mutate({ ...form, name: form.name.trim() }, { onError: error => setErrorText(safeError(error)) });
  }
  return <section className="monetization-panel" aria-labelledby="offers-manage-title">
    <div className="monetization-heading"><h3 id="offers-manage-title">Управление офферами</h3><span>{isLoading ? 'Загрузка…' : data.length + ' записей'}</span>{canManage && <button className="crm-action-button" type="button" onClick={() => { setEditing(null); setForm(emptyOffer); setErrorText(''); }}>Добавить</button>}</div>
    {isError && <p role="alert">Нет доступа к офферам или данные временно недоступны.</p>}
    <div className="monetization-table-wrap"><table className="monetization-table"><thead><tr><th>Оффер</th><th>Категория</th><th>Модель</th><th>Комиссия</th><th>Статус</th><th>Действие</th></tr></thead><tbody>
      {data.map(item => <tr key={item.id}><td className="monetization-title">{item.name}</td><td>{item.category || '—'}</td><td>{item.commission_type}</td><td>{item.commission_value === null ? '—' : String(item.commission_value) + ' ' + (item.commission_currency ?? '')}</td><td>{item.status}</td><td>{canManage && <button className="crm-text-button" type="button" onClick={() => startEdit(item)}>Изменить</button>}</td></tr>)}
      {!isLoading && !isError && data.length === 0 && <tr><td colSpan={6}>Пока нет офферов.</td></tr>}
    </tbody></table></div>
    <div className="crm-form-card" hidden={!canManage}><h4>{editing ? 'Редактирование оффера' : 'Новый оффер'}</h4><form onSubmit={submit}>
      <label>Название *<input required value={form.name} onChange={e => setForm(v => ({ ...v, name: e.target.value }))}/></label>
      <label>Категория<input value={form.category ?? ''} onChange={e => setForm(v => ({ ...v, category: e.target.value || null }))}/></label>
      <label>Модель комиссии<select value={form.commission_type ?? 'unknown'} onChange={e => setForm(v => ({ ...v, commission_type: e.target.value }))}>{commissionTypes.map(s => <option key={s} value={s}>{s}</option>)}</select></label>
      <label>Комиссия<input type="number" min="0" step="0.01" value={form.commission_value ?? ''} onChange={e => setForm(v => ({ ...v, commission_value: e.target.value === '' ? null : Number(e.target.value) }))}/></label>
      <label>Валюта<input maxLength={3} value={form.commission_currency ?? ''} onChange={e => setForm(v => ({ ...v, commission_currency: e.target.value.toUpperCase() || null }))}/></label>
      <label>Cookie, дней<input type="number" min="0" step="1" value={form.cookie_days ?? ''} onChange={e => setForm(v => ({ ...v, cookie_days: e.target.value === '' ? null : Number(e.target.value) }))}/></label>
      <label>Статус<select value={form.status ?? 'research'} onChange={e => setForm(v => ({ ...v, status: e.target.value }))}>{offerStatuses.map(s => <option key={s} value={s}>{s}</option>)}</select></label>
      <label>Ссылка на источник<input type="url" value={form.source_url ?? ''} onChange={e => setForm(v => ({ ...v, source_url: e.target.value || null }))}/></label>
      <label>Лендинг<input type="url" value={form.landing_url ?? ''} onChange={e => setForm(v => ({ ...v, landing_url: e.target.value || null }))}/></label>
      <label>Партнёрская ссылка<input type="url" value={form.affiliate_url ?? ''} onChange={e => setForm(v => ({ ...v, affiliate_url: e.target.value || null }))}/></label>
      <label className="crm-form-wide">Заметки<textarea rows={2} value={form.notes ?? ''} onChange={e => setForm(v => ({ ...v, notes: e.target.value || null }))}/></label>
      {errorText && <p role="alert" className="crm-form-wide">{errorText}</p>}
      <div className="crm-form-actions"><button type="button" className="secondary-button" onClick={() => { setEditing(null); setForm(emptyOffer); setErrorText(''); }}>Сбросить</button><button type="submit" disabled={mutation.isPending}>{mutation.isPending ? 'Сохраняем…' : 'Сохранить'}</button></div>
    </form></div>
  </section>;
}

export default function AffiliateManagementPanel({ directionId }: { directionId: string }) {
  const { enabled: workspaceMode } = useWorkspace();
  if (workspaceMode) {
    return <section className="monetization-panel" aria-labelledby="affiliate-registry-locked">
      <h3 id="affiliate-registry-locked">Рекламодатели и реестр офферов</h3>
      <p role="status">Раздел временно закрыт в режиме рабочих пространств. Для рекламодателей и офферов ещё не завершены проверка прав на исторические данные, назначение владельца и tenant-RLS. Данные не переносятся и не показываются автоматически.</p>
    </section>;
  }
  return <><AdvertisersPanel directionId={directionId}/><OffersManagementPanel directionId={directionId}/></>;
}
