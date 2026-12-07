import { useMemo, useState, type FormEvent } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import type { SupabaseClient } from '@supabase/supabase-js';
import { getSupabaseClient } from '../../integrations/supabase/client';
import { useAuth } from '../auth/AuthProvider';
import { useWorkspace } from '../workspaces/WorkspaceProvider';
import { assertAffiliateCatalogRead, assertAffiliateWorkspaceScope } from './affiliateWorkspaceDataContract';
import {
  buildPublicTrackingUrl,
  isSafeAffiliateDestination,
  resolveProviderClickIdParameter,
} from './affiliateTrackingUrl';

type CatalogOffer = {
  id: string;
  provider_id: string;
  network_name: string | null;
  advertiser_name: string | null;
  program_name: string | null;
  offer_name: string;
  category: string | null;
  commission_terms: Record<string, unknown>;
  cookie_days: number | null;
  source_url: string | null;
  verified_at: string;
};

type WorkspaceOffer = {
  id: string;
  workspace_id: string;
  direction_id: string;
  catalog_offer_id: string | null;
  offer_name_snapshot: string;
  advertiser_name_snapshot: string | null;
  program_name_snapshot: string | null;
  commission_terms_snapshot: Record<string, unknown>;
  affiliate_url: string | null;
  external_account_ref: string | null;
  enrollment_status: 'draft' | 'applied' | 'approved' | 'rejected' | 'paused' | 'ended';
  approved_at: string | null;
  terms_accepted_at: string | null;
  created_at: string;
};

type Campaign = {
  id: string;
  name: string;
  workspace_offer_id: string;
  channel: string;
  status: string;
  created_at: string;
};

type TrackingLink = {
  id: string;
  label: string;
  tracking_id: string;
  tracking_url: string | null;
  destination_url: string;
  status: 'draft' | 'active' | 'paused' | 'expired';
  campaign_id: string;
  workspace_offer_id: string;
  click_id_parameter: string | null;
  created_at: string;
};

const enrollmentLabels: Record<WorkspaceOffer['enrollment_status'], string> = {
  draft: 'Черновик',
  applied: 'Заявка отправлена',
  approved: 'Подтверждено вручную',
  rejected: 'Отклонено',
  paused: 'Приостановлено',
  ended: 'Завершено',
};

const linkLabels: Record<TrackingLink['status'], string> = {
  draft: 'Черновик',
  active: 'Активна',
  paused: 'Приостановлена',
  expired: 'Истекла',
};

const EMPTY_CATALOG: CatalogOffer[] = [];
const EMPTY_ENROLLMENTS: WorkspaceOffer[] = [];
const EMPTY_CAMPAIGNS: Campaign[] = [];
const EMPTY_LINKS: TrackingLink[] = [];

function errorMessage(error: unknown, fallback: string): string {
  if (error instanceof Error && error.message) return error.message;
  return fallback;
}

export default function AffiliateEnrollmentWorkspace({ directionId }: { directionId: string }) {
  const { user } = useAuth();
  const { enabled: workspaceMode, tenantDataReady, activeWorkspace } = useWorkspace();
  const workspaceId = activeWorkspace?.workspace_id ?? '';
  const client = getSupabaseClient() as unknown as SupabaseClient;
  const queryClient = useQueryClient();
  const ingressBaseUrl = import.meta.env.VITE_AFFILIATE_INGRESS_BASE_URL as string | undefined;

  const [catalogOfferId, setCatalogOfferId] = useState('');
  const [enrollmentAffiliateUrl, setEnrollmentAffiliateUrl] = useState('');
  const [externalAccountRef, setExternalAccountRef] = useState('');
  const [enrollmentUrls, setEnrollmentUrls] = useState<Record<string, string>>({});
  const [acceptedTerms, setAcceptedTerms] = useState<Record<string, boolean>>({});
  const [campaignName, setCampaignName] = useState('');
  const [campaignChannel, setCampaignChannel] = useState('website');
  const [selectedEnrollmentForCampaignId, setSelectedEnrollmentForCampaignId] = useState('');
  const [selectedCampaignForLinkId, setSelectedCampaignForLinkId] = useState('');
  const [trackingLabel, setTrackingLabel] = useState('');
  const [notice, setNotice] = useState('');

  const queryKeyBase = ['affiliate-enrollment-workspace', workspaceId, directionId];

  const catalogQuery = useQuery({
    queryKey: [...queryKeyBase, 'catalog'],
    enabled: Boolean(workspaceMode && tenantDataReady && workspaceId && directionId),
    queryFn: async (): Promise<CatalogOffer[]> => {
      assertAffiliateCatalogRead('affiliate_catalog_offers', 'read');
      const { data, error } = await client
        .from('affiliate_catalog_offers')
        .select('id,provider_id,network_name,advertiser_name,program_name,offer_name,category,commission_terms,cookie_days,source_url,verified_at')
        .eq('is_published', true)
        .not('verified_at', 'is', null)
        .order('offer_name', { ascending: true });
      if (error) throw error;
      return (data ?? []) as unknown as CatalogOffer[];
    },
    staleTime: 60_000,
  });

  const enrollmentsQuery = useQuery({
    queryKey: [...queryKeyBase, 'enrollments'],
    enabled: Boolean(workspaceMode && tenantDataReady && workspaceId && directionId),
    queryFn: async (): Promise<WorkspaceOffer[]> => {
      assertAffiliateWorkspaceScope('affiliate_workspace_offers', workspaceMode, workspaceId, 'read');
      const { data, error } = await client
        .from('affiliate_workspace_offers')
        .select('id,workspace_id,direction_id,catalog_offer_id,offer_name_snapshot,advertiser_name_snapshot,program_name_snapshot,commission_terms_snapshot,affiliate_url,external_account_ref,enrollment_status,approved_at,terms_accepted_at,created_at')
        .eq('workspace_id', workspaceId)
        .eq('direction_id', directionId)
        .order('created_at', { ascending: false });
      if (error) throw error;
      return (data ?? []) as unknown as WorkspaceOffer[];
    },
    staleTime: 30_000,
  });

  const campaignsQuery = useQuery({
    queryKey: [...queryKeyBase, 'campaigns'],
    enabled: Boolean(workspaceMode && tenantDataReady && workspaceId && directionId),
    queryFn: async (): Promise<Campaign[]> => {
      assertAffiliateWorkspaceScope('affiliate_campaigns', workspaceMode, workspaceId, 'read');
      const { data, error } = await client
        .from('affiliate_campaigns')
        .select('id,name,workspace_offer_id,channel,status,created_at')
        .eq('workspace_id', workspaceId)
        .eq('direction_id', directionId)
        .not('workspace_offer_id', 'is', null)
        .order('created_at', { ascending: false });
      if (error) throw error;
      return (data ?? []) as unknown as Campaign[];
    },
    staleTime: 30_000,
  });

  const linksQuery = useQuery({
    queryKey: [...queryKeyBase, 'tracking-links'],
    enabled: Boolean(workspaceMode && tenantDataReady && workspaceId && directionId),
    queryFn: async (): Promise<TrackingLink[]> => {
      assertAffiliateWorkspaceScope('affiliate_tracking_links', workspaceMode, workspaceId, 'read');
      const { data, error } = await client
        .from('affiliate_tracking_links')
        .select('id,label,tracking_id,tracking_url,destination_url,status,campaign_id,workspace_offer_id,click_id_parameter,created_at')
        .eq('workspace_id', workspaceId)
        .eq('direction_id', directionId)
        .not('workspace_offer_id', 'is', null)
        .order('created_at', { ascending: false });
      if (error) throw error;
      return (data ?? []) as unknown as TrackingLink[];
    },
    staleTime: 30_000,
  });

  const catalog = catalogQuery.data ?? EMPTY_CATALOG;
  const enrollments = enrollmentsQuery.data ?? EMPTY_ENROLLMENTS;
  const campaigns = campaignsQuery.data ?? EMPTY_CAMPAIGNS;
  const links = linksQuery.data ?? EMPTY_LINKS;
  const catalogById = useMemo(() => new Map(catalog.map((item) => [item.id, item])), [catalog]);
  const enrollmentById = useMemo(() => new Map(enrollments.map((item) => [item.id, item])), [enrollments]);
  const approvedEnrollments = enrollments.filter((item) => item.enrollment_status === 'approved');

  const invalidateWorkspace = async () => {
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: [...queryKeyBase, 'catalog'] }),
      queryClient.invalidateQueries({ queryKey: [...queryKeyBase, 'enrollments'] }),
      queryClient.invalidateQueries({ queryKey: [...queryKeyBase, 'campaigns'] }),
      queryClient.invalidateQueries({ queryKey: [...queryKeyBase, 'tracking-links'] }),
    ]);
  };

  const createEnrollment = useMutation({
    mutationFn: async () => {
      assertAffiliateWorkspaceScope('affiliate_workspace_offers', workspaceMode, workspaceId, 'write');
      const selected = catalogById.get(catalogOfferId);
      if (!selected) throw new Error('Выберите опубликованное предложение из проверенного каталога.');
      if (enrollmentAffiliateUrl && !isSafeAffiliateDestination(enrollmentAffiliateUrl)) {
        throw new Error('Партнёрская ссылка должна использовать HTTPS и не содержать встроенные логин/пароль.');
      }
      const { error } = await client.from('affiliate_workspace_offers').insert({
        workspace_id: workspaceId,
        direction_id: directionId,
        catalog_offer_id: selected.id,
        offer_name_snapshot: selected.offer_name,
        advertiser_name_snapshot: selected.advertiser_name,
        program_name_snapshot: selected.program_name,
        commission_terms_snapshot: selected.commission_terms ?? {},
        affiliate_url: enrollmentAffiliateUrl.trim() || null,
        external_account_ref: externalAccountRef.trim() || null,
        enrollment_status: 'draft',
        created_by: user?.id ?? null,
      });
      if (error) throw error;
    },
    onSuccess: async () => {
      setCatalogOfferId('');
      setEnrollmentAffiliateUrl('');
      setExternalAccountRef('');
      setNotice('Подключение предложения создано как черновик. Для запуска сначала подтвердите заявку и условия партнёрской программы.');
      await invalidateWorkspace();
    },
  });

  const updateEnrollment = useMutation({
    mutationFn: async (input: {
      enrollment: WorkspaceOffer;
      status: WorkspaceOffer['enrollment_status'];
    }) => {
      assertAffiliateWorkspaceScope('affiliate_workspace_offers', workspaceMode, workspaceId, 'write');
      const affiliateUrl = (enrollmentUrls[input.enrollment.id] ?? input.enrollment.affiliate_url ?? '').trim();
      if (affiliateUrl && !isSafeAffiliateDestination(affiliateUrl)) {
        throw new Error('Партнёрская ссылка должна использовать HTTPS и не содержать встроенные логин/пароль.');
      }
      if (input.status === 'approved' && (!affiliateUrl || (!input.enrollment.terms_accepted_at && !acceptedTerms[input.enrollment.id]))) {
        throw new Error('Для подтверждения укажите партнёрскую ссылку и отметьте принятие условий программы.');
      }
      const now = new Date().toISOString();
      const patch = {
        enrollment_status: input.status,
        affiliate_url: affiliateUrl || null,
        approved_at: input.status === 'approved' ? now : input.enrollment.approved_at,
        terms_accepted_at: input.status === 'approved' ? now : input.enrollment.terms_accepted_at,
        updated_at: now,
      };
      const { error } = await client
        .from('affiliate_workspace_offers')
        .update(patch)
        .eq('id', input.enrollment.id)
        .eq('workspace_id', workspaceId)
        .eq('direction_id', directionId);
      if (error) throw error;
    },
    onSuccess: async () => {
      setNotice('Статус подключения обновлён.');
      await invalidateWorkspace();
    },
  });

  const createCampaign = useMutation({
    mutationFn: async () => {
      assertAffiliateWorkspaceScope('affiliate_campaigns', workspaceMode, workspaceId, 'write');
      const selected = enrollmentById.get(selectedEnrollmentForCampaignId);
      if (!selected || selected.enrollment_status !== 'approved') {
        throw new Error('Кампания может быть создана только на основе подтверждённого подключения.');
      }
      if (!campaignName.trim()) throw new Error('Укажите название кампании.');
      const { error } = await client.from('affiliate_campaigns').insert({
        workspace_id: workspaceId,
        direction_id: directionId,
        workspace_offer_id: selected.id,
        offer_id: null,
        name: campaignName.trim(),
        channel: campaignChannel,
        status: 'draft',
        budget: 0,
        budget_currency: 'RUB',
        source: 'affiliate',
        medium: 'referral',
        created_by: user?.id ?? null,
      });
      if (error) throw error;
    },
    onSuccess: async () => {
      setCampaignName('');
      setSelectedEnrollmentForCampaignId('');
      setNotice('Кампания создана в статусе «Черновик».');
      await invalidateWorkspace();
    },
  });

  const createTrackingLink = useMutation({
    mutationFn: async () => {
      assertAffiliateWorkspaceScope('affiliate_tracking_links', workspaceMode, workspaceId, 'write');
      const selectedCampaign = campaigns.find((item) => item.id === selectedCampaignForLinkId);
      if (!selectedCampaign) throw new Error('Выберите кампанию.');
      const enrollment = enrollmentById.get(selectedCampaign.workspace_offer_id);
      if (!enrollment || enrollment.enrollment_status !== 'approved' || !enrollment.affiliate_url) {
        throw new Error('Для кампании требуется подтверждённое подключение с партнёрской ссылкой.');
      }
      const providerId = enrollment.catalog_offer_id
        ? catalogById.get(enrollment.catalog_offer_id)?.provider_id
        : null;
      const providerMapping = resolveProviderClickIdParameter(providerId, enrollment.affiliate_url);
      if (!providerMapping.ok) {
        throw new Error(providerMapping.reason === 'provider_not_supported'
          ? 'Автоматическая атрибуция пока поддерживает только проверенные стандартные ссылки Admitad.'
          : 'Для Admitad используйте стандартную ссылку ad.admitad.com/g/ или /goto/. Прямые ссылки рекламодателя пока не поддерживаются.');
      }
      if (!isSafeAffiliateDestination(enrollment.affiliate_url)) {
        throw new Error('Партнёрская ссылка должна использовать HTTPS.');
      }
      if (!trackingLabel.trim()) throw new Error('Укажите название tracking link.');
      const trackingId = crypto.randomUUID();
      const trackingUrl = buildPublicTrackingUrl(trackingId, ingressBaseUrl);
      const { error } = await client.from('affiliate_tracking_links').insert({
        workspace_id: workspaceId,
        direction_id: directionId,
        campaign_id: selectedCampaign.id,
        workspace_offer_id: enrollment.id,
        offer_id: null,
        label: trackingLabel.trim(),
        tracking_id: trackingId,
        tracking_url: trackingUrl,
        destination_url: enrollment.affiliate_url,
        click_id_parameter: providerMapping.clickIdParameter,
        status: 'draft',
        source: 'affiliate',
        medium: 'referral',
        campaign: selectedCampaign.name,
        created_by: user?.id ?? null,
      });
      if (error) throw error;
    },
    onSuccess: async () => {
      setTrackingLabel('');
      setSelectedCampaignForLinkId('');
      setNotice(ingressBaseUrl
        ? 'Tracking link создан как черновик. Проверьте переход и активируйте его после staging-проверки.'
        : 'Tracking link сохранён как черновик. Публичный адрес появится после подключения Cloudflare ingress.');
      await invalidateWorkspace();
    },
  });

  const updateLinkStatus = useMutation({
    mutationFn: async (input: { link: TrackingLink; status: 'active' | 'paused' }) => {
      assertAffiliateWorkspaceScope('affiliate_tracking_links', workspaceMode, workspaceId, 'write');
      if (input.status === 'active' && !input.link.tracking_url) {
        throw new Error('Нельзя активировать ссылку без настроенного публичного ingress URL.');
      }
      if (input.status === 'active') {
        const enrollment = enrollmentById.get(input.link.workspace_offer_id);
        if (!enrollment || enrollment.enrollment_status !== 'approved') {
          throw new Error('Нельзя активировать ссылку без действующего подтверждённого подключения.');
        }
        if (!ingressBaseUrl) {
          throw new Error('Cloudflare click ingress ещё не настроен.');
        }
      }
      const { error } = await client
        .from('affiliate_tracking_links')
        .update({ status: input.status })
        .eq('id', input.link.id)
        .eq('workspace_id', workspaceId)
        .eq('direction_id', directionId);
      if (error) throw error;
    },
    onSuccess: async () => {
      setNotice('Статус tracking link обновлён.');
      await invalidateWorkspace();
    },
  });

  const queryFailed = catalogQuery.isError || enrollmentsQuery.isError || campaignsQuery.isError || linksQuery.isError;

  if (!workspaceMode || !tenantDataReady || !workspaceId) {
    return <section className="monetization-panel" aria-label="Affiliate workspace">
      <h3>Партнёрская монетизация</h3>
      <p role="alert">Модуль закрыт до подтверждения workspace identity, tenant RLS и схемы affiliate enrollment. Исторические записи не показываются и не переназначаются автоматически.</p>
    </section>;
  }

  return <section className="affiliate-enrollment-workspace" aria-labelledby="affiliate-enrollment-title">
    <div className="monetization-heading">
      <h3 id="affiliate-enrollment-title">Партнёрская монетизация</h3>
      <span>{activeWorkspace?.workspace_name ?? 'Рабочая область'}</span>
    </div>

    {queryFailed && <p className="affiliate-workflow-error" role="alert">
      Схема общего каталога или workspace enrollment пока недоступна. Проверьте миграции и RLS; приложение не переключается на legacy-таблицы.
    </p>}
    {notice && <p className="affiliate-workflow-notice" role="status">{notice}</p>}
    {createEnrollment.isError && <p className="affiliate-workflow-error" role="alert">{errorMessage(createEnrollment.error, 'Не удалось создать подключение.')}</p>}
    {updateEnrollment.isError && <p className="affiliate-workflow-error" role="alert">{errorMessage(updateEnrollment.error, 'Не удалось обновить подключение.')}</p>}
    {createCampaign.isError && <p className="affiliate-workflow-error" role="alert">{errorMessage(createCampaign.error, 'Не удалось создать кампанию.')}</p>}
    {createTrackingLink.isError && <p className="affiliate-workflow-error" role="alert">{errorMessage(createTrackingLink.error, 'Не удалось создать tracking link.')}</p>}
    {updateLinkStatus.isError && <p className="affiliate-workflow-error" role="alert">{errorMessage(updateLinkStatus.error, 'Не удалось изменить статус ссылки.')}</p>}

    <div className="affiliate-workflow-grid">
      <section className="monetization-panel">
        <h4>Проверенный каталог</h4>
        <p className="affiliate-workflow-muted">Показываются только опубликованные и проверенные предложения. Старые записи не импортируются без подтверждённого владельца.</p>
        {catalogQuery.isLoading && <p role="status">Загружаем каталог…</p>}
        {!catalogQuery.isLoading && !catalogQuery.isError && catalog.length === 0 && <p className="affiliate-workflow-empty">Проверенных предложений пока нет. Каталог будет пополняться только подтверждёнными источниками.</p>}
        {!!catalog.length && <div className="affiliate-catalog-list">
          {catalog.map((offer) => {
            const alreadyEnrolled = enrollments.some((item) => item.catalog_offer_id === offer.id);
            return <article className="affiliate-catalog-card" key={offer.id}>
              <div>
                <strong>{offer.offer_name}</strong>
                <p>{[offer.network_name, offer.advertiser_name, offer.program_name].filter(Boolean).join(' · ')}</p>
                <small>{offer.provider_id} · {offer.category ?? 'Без категории'}{offer.cookie_days ? ` · cookie ${offer.cookie_days} дн.` : ''}</small>
              </div>
              <button type="button" disabled={alreadyEnrolled || createEnrollment.isPending} onClick={() => {
                setCatalogOfferId(offer.id);
                setNotice('');
              }}>{alreadyEnrolled ? 'Уже подключено' : 'Подключить'}</button>
            </article>;
          })}
        </div>}
        {catalogOfferId && <form className="affiliate-workflow-form" onSubmit={(event: FormEvent) => {
          event.preventDefault();
          createEnrollment.mutate();
        }}>
          <h5>Новое подключение</h5>
          <label>Партнёрская ссылка (можно добавить после одобрения)
            <input type="url" value={enrollmentAffiliateUrl} onChange={(event) => setEnrollmentAffiliateUrl(event.target.value)} placeholder="https://..." />
          </label>
          <label>Внешний ID аккаунта / заявки
            <input value={externalAccountRef} onChange={(event) => setExternalAccountRef(event.target.value)} placeholder="Необязательно" />
          </label>
          <div className="affiliate-workflow-actions">
            <button type="submit" disabled={createEnrollment.isPending}>{createEnrollment.isPending ? 'Сохраняем…' : 'Создать черновик'}</button>
            <button type="button" className="secondary-button" onClick={() => setCatalogOfferId('')}>Отмена</button>
          </div>
        </form>}
      </section>

      <section className="monetization-panel">
        <h4>Подключения рабочего пространства</h4>
        {enrollmentsQuery.isLoading && <p role="status">Загружаем подключения…</p>}
        {!enrollmentsQuery.isLoading && !enrollmentsQuery.isError && enrollments.length === 0 && <p className="affiliate-workflow-empty">Подключений пока нет. Выберите предложение из проверенного каталога.</p>}
        <div className="affiliate-enrollment-list">
          {enrollments.map((item) => {
            const provider = item.catalog_offer_id ? catalogById.get(item.catalog_offer_id)?.provider_id ?? 'unknown' : 'manual';
            const url = enrollmentUrls[item.id] ?? item.affiliate_url ?? '';
            return <article className="affiliate-enrollment-card" key={item.id}>
              <div className="affiliate-enrollment-title">
                <div><strong>{item.offer_name_snapshot}</strong><small>{[item.advertiser_name_snapshot, item.program_name_snapshot, provider].filter(Boolean).join(' · ')}</small></div>
                <span className="monetization-status">{enrollmentLabels[item.enrollment_status]}</span>
              </div>
              <label>Партнёрская ссылка
                <input type="url" value={url} onChange={(event) => setEnrollmentUrls((current) => ({ ...current, [item.id]: event.target.value }))} placeholder="https://..." />
              </label>
              <label>Внешний ID аккаунта / заявки
                <input value={item.external_account_ref ?? ''} readOnly aria-label="Внешний ID аккаунта или заявки" />
              </label>
              {item.enrollment_status !== 'approved' && <label className="affiliate-terms-check">
                <input type="checkbox" checked={Boolean(acceptedTerms[item.id] || item.terms_accepted_at)} disabled={Boolean(item.terms_accepted_at)} onChange={(event) => setAcceptedTerms((current) => ({ ...current, [item.id]: event.target.checked }))} />
                Я проверил(а) условия программы и принимаю их
              </label>}
              <div className="affiliate-workflow-actions">
                {item.enrollment_status === 'draft' && <button type="button" disabled={updateEnrollment.isPending} onClick={() => updateEnrollment.mutate({ enrollment: item, status: 'applied' })}>Заявка отправлена</button>}
                {item.enrollment_status !== 'approved' && item.enrollment_status !== 'ended' && <button type="button" disabled={updateEnrollment.isPending} onClick={() => updateEnrollment.mutate({ enrollment: item, status: 'approved' })}>Отметить подтверждённым вручную</button>}
                {item.enrollment_status === 'approved' && <button type="button" className="secondary-button" disabled={updateEnrollment.isPending} onClick={() => updateEnrollment.mutate({ enrollment: item, status: 'paused' })}>Приостановить</button>}
                {item.enrollment_status === 'paused' && <button type="button" disabled={updateEnrollment.isPending} onClick={() => updateEnrollment.mutate({ enrollment: item, status: 'approved' })}>Возобновить</button>}
              </div>
              {item.enrollment_status === 'approved' && <p className="affiliate-workflow-muted">Подключение отмечено как подтверждённое пользователем. Проверка фактического статуса у партнёрской сети выполняется отдельно.</p>}
            </article>;
          })}
        </div>
      </section>
    </div>

    <section className="monetization-panel">
      <h4>Кампании</h4>
      <form className="affiliate-workflow-form affiliate-campaign-form" onSubmit={(event: FormEvent) => {
        event.preventDefault();
        createCampaign.mutate();
      }}>
        <label>Подключение, подтверждённое вручную
          <select value={selectedEnrollmentForCampaignId} onChange={(event) => setSelectedEnrollmentForCampaignId(event.target.value)}>
            <option value="">Выберите подключение</option>
            {approvedEnrollments.map((item) => <option key={item.id} value={item.id}>{item.offer_name_snapshot}</option>)}
          </select>
        </label>
        <label>Название кампании
          <input value={campaignName} onChange={(event) => setCampaignName(event.target.value)} placeholder="Например, Telegram · декабрь" />
        </label>
        <label>Канал
          <select value={campaignChannel} onChange={(event) => setCampaignChannel(event.target.value)}>
            <option value="website">Сайт</option>
            <option value="telegram">Telegram</option>
            <option value="youtube">YouTube</option>
            <option value="vk">VK</option>
            <option value="social">Социальные сети</option>
            <option value="email">Email</option>
            <option value="other">Другое</option>
          </select>
        </label>
        <button type="submit" disabled={createCampaign.isPending || approvedEnrollments.length === 0}>{createCampaign.isPending ? 'Создаём…' : 'Создать черновик кампании'}</button>
      </form>
      {campaigns.length > 0 && <div className="monetization-table-wrap"><table className="monetization-table">
        <thead><tr><th>Кампания</th><th>Подключение</th><th>Канал</th><th>Статус</th></tr></thead>
        <tbody>{campaigns.map((item) => <tr key={item.id}>
          <td className="monetization-title">{item.name}</td>
          <td>{enrollmentById.get(item.workspace_offer_id)?.offer_name_snapshot ?? '—'}</td>
          <td>{item.channel}</td>
          <td><span className="monetization-status">{item.status}</span></td>
        </tr>)}</tbody>
      </table></div>}
    </section>

    <section className="monetization-panel">
      <h4>Tracking links</h4>
      <p className="affiliate-workflow-muted">На этом этапе автоматическая SubID4-атрибуция поддерживает стандартные ссылки Admitad. Прямые ссылки рекламодателей и другие сети требуют отдельного проверенного адаптера.</p>
      <form className="affiliate-workflow-form affiliate-link-form" onSubmit={(event: FormEvent) => {
        event.preventDefault();
        createTrackingLink.mutate();
      }}>
        <label>Кампания
          <select value={selectedCampaignForLinkId} onChange={(event) => setSelectedCampaignForLinkId(event.target.value)}>
            <option value="">Выберите кампанию</option>
            {campaigns.filter((item) => item.status !== 'cancelled').map((item) => <option key={item.id} value={item.id}>{item.name}</option>)}
          </select>
        </label>
        <label>Название tracking link
          <input value={trackingLabel} onChange={(event) => setTrackingLabel(event.target.value)} placeholder="Например, Telegram post 01" />
        </label>
        <button type="submit" disabled={createTrackingLink.isPending || campaigns.length === 0}>{createTrackingLink.isPending ? 'Создаём…' : 'Создать tracking link'}</button>
      </form>
      {!ingressBaseUrl && <p className="affiliate-workflow-warning">Cloudflare click ingress ещё не подключён к интерфейсу. Ссылки будут сохранены как черновики без публичного URL.</p>}
      {links.length > 0 && <div className="monetization-table-wrap"><table className="monetization-table">
        <thead><tr><th>Название</th><th>Кампания</th><th>Публичная ссылка</th><th>Статус</th><th>Действия</th></tr></thead>
        <tbody>{links.map((item) => <tr key={item.id}>
          <td className="monetization-title">{item.label}</td>
          <td>{campaigns.find((campaign) => campaign.id === item.campaign_id)?.name ?? '—'}</td>
          <td>{item.tracking_url ? <button type="button" className="secondary-button" onClick={() => {
            if (!navigator.clipboard?.writeText) {
              setNotice('Буфер обмена недоступен в этом браузере.');
              return;
            }
            void navigator.clipboard.writeText(item.tracking_url!).then(
              () => setNotice('Tracking URL скопирован.'),
              () => setNotice('Не удалось скопировать URL; откройте его в деталях ссылки.'),
            );
          }}>Копировать URL</button> : 'Ingress не настроен'}</td>
          <td><span className="monetization-status">{linkLabels[item.status]}</span></td>
          <td><div className="affiliate-workflow-actions">
            {item.status !== 'active' && item.tracking_url && <button type="button" disabled={updateLinkStatus.isPending} onClick={() => updateLinkStatus.mutate({ link: item, status: 'active' })}>Активировать</button>}
            {item.status === 'active' && <button type="button" className="secondary-button" disabled={updateLinkStatus.isPending} onClick={() => updateLinkStatus.mutate({ link: item, status: 'paused' })}>Пауза</button>}
          </div></td>
        </tr>)}</tbody>
      </table></div>}
    </section>
  </section>;
}
