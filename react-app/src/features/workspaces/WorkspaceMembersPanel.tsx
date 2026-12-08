import { useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useWorkspace } from './WorkspaceProvider';
import { useAuth } from '../auth/AuthProvider';
import {
  inviteWorkspaceMember, isValidInvitationEmail, listWorkspaceInvitations, listWorkspaceMembers,
  revokeWorkspaceInvitation, updateWorkspaceMember, type WorkspaceInviteRole, type WorkspaceMember
} from './workspaceMembershipApi';

const ROLE_LABELS: Record<string, string> = {
  owner: 'Владелец', admin: 'Администратор', manager: 'Менеджер',
  operator: 'Оператор', analyst: 'Аналитик', finance_viewer: 'Финансовый наблюдатель'
};
const INVITE_ROLES: WorkspaceInviteRole[] = ['admin', 'manager', 'operator', 'analyst', 'finance_viewer'];

export default function WorkspaceMembersPanel() {
  const { activeWorkspace, can } = useWorkspace();
  const { user } = useAuth();
  const queryClient = useQueryClient();
  const [email, setEmail] = useState('');
  const [role, setRole] = useState<WorkspaceInviteRole>('operator');
  const [inviteUrl, setInviteUrl] = useState('');
  const [feedback, setFeedback] = useState('');
  const workspaceId = activeWorkspace?.workspace_id ?? '';
  const enabled = import.meta.env.VITE_ENABLE_WORKSPACE_MEMBERSHIP_UI === 'true';
  const allowed = can('members.manage');

  const refresh = async () => {
    await queryClient.invalidateQueries({ queryKey: ['workspace-members', workspaceId] });
    await queryClient.invalidateQueries({ queryKey: ['workspace-invitations', workspaceId] });
    await queryClient.invalidateQueries({ queryKey: ['workspace-memberships'] });
  };

  const invitationsQuery = useQuery({
    queryKey: ['workspace-invitations', workspaceId],
    enabled: Boolean(enabled && allowed && workspaceId),
    queryFn: () => listWorkspaceInvitations(workspaceId),
    staleTime: 15_000
  });

  const revokeMutation = useMutation({
    mutationFn: (invitationId: string) => revokeWorkspaceInvitation(workspaceId, invitationId),
    onSuccess: refresh,
    onError: () => setFeedback('Не удалось отозвать приглашение. Повторите попытку позже.')
  });

  const membersQuery = useQuery({
    queryKey: ['workspace-members', workspaceId],
    enabled: Boolean(enabled && allowed && workspaceId),
    queryFn: () => listWorkspaceMembers(workspaceId),
    staleTime: 15_000
  });

  const inviteMutation = useMutation({
    mutationFn: () => inviteWorkspaceMember(workspaceId, email, role),
    onSuccess: async (result) => {
      setInviteUrl(result.invitation_url);
      setEmail('');
      setFeedback('Приглашение создано. Ссылка показывается один раз — сохраните её и передайте приглашённому безопасным способом.');
      await refresh();
    },
    onError: () => setFeedback('Не удалось создать приглашение. Проверьте, что серверная функция и SQL-контракт установлены в изолированной среде.')
  });

  const updateMutation = useMutation({
    mutationFn: ({ member, nextRole, nextStatus }: {
      member: WorkspaceMember; nextRole: string; nextStatus: 'active' | 'suspended'
    }) => updateWorkspaceMember(workspaceId, member, nextRole as WorkspaceInviteRole, nextStatus),
    onSuccess: refresh,
    onError: () => setFeedback('Изменение не выполнено. Сервер отклонил операцию или контракт пока недоступен.')
  });

  const members = membersQuery.data ?? [];
  const invitations = invitationsQuery.data ?? [];
  const roleOptions = useMemo(
    () => activeWorkspace?.role === 'owner' ? INVITE_ROLES : INVITE_ROLES.filter((item) => item !== 'admin'),
    [activeWorkspace?.role]
  );

  if (!enabled) {
    return <section className="workspace-members"><h2>Участники рабочей области</h2><p role="status">Интерфейс подготовлен, но выключен до установки и проверки G15/G16 SQL и Edge Function в изолированной среде. Production не подключён.</p></section>;
  }
  if (!allowed || !activeWorkspace) {
    return <section className="workspace-members"><h2>Участники рабочей области</h2><p role="alert">Управление участниками доступно только владельцу или администратору рабочей области.</p></section>;
  }

  return (
    <section className="workspace-members" aria-labelledby="members-title">
      <div className="workspace-members-heading">
        <div><p className="eyebrow">Настройки доступа</p><h2 id="members-title">Участники · {activeWorkspace.workspace_name}</h2></div>
        <button type="button" className="secondary-button" onClick={() => void membersQuery.refetch()} disabled={membersQuery.isFetching}>Обновить</button>
      </div>
      <p className="workspace-members-note">Роли и статусы проверяются сервером. Эта панель не выдаёт владельца и не меняет финансовые права.</p>

      <form className="workspace-invite-form" onSubmit={(event) => {
        event.preventDefault();
        setFeedback('');
        setInviteUrl('');
        if (!isValidInvitationEmail(email)) { setFeedback('Укажите корректный email.'); return; }
        inviteMutation.mutate();
      }}>
        <label>Email участника<input type="email" autoComplete="email" maxLength={320} value={email} onChange={(event) => setEmail(event.target.value)} placeholder="name@example.com" required /></label>
        <label>Роль<select value={role} onChange={(event) => setRole(event.target.value as WorkspaceInviteRole)}>{roleOptions.map((item) => <option key={item} value={item}>{ROLE_LABELS[item]}</option>)}</select></label>
        <button type="submit" disabled={inviteMutation.isPending}>{inviteMutation.isPending ? 'Создаём…' : 'Создать приглашение'}</button>
      </form>

      {inviteUrl && <div className="workspace-invite-result"><strong>Ссылка приглашения · ручная отправка</strong><input aria-label="Ссылка приглашения" readOnly value={inviteUrl} onFocus={(event) => event.currentTarget.select()} /><button type="button" className="secondary-button" onClick={() => {
        if (navigator.clipboard?.writeText) void navigator.clipboard.writeText(inviteUrl).then(() => setFeedback('Ссылка скопирована.')).catch(() => setFeedback('Скопируйте ссылку из поля выше.'));
        else setFeedback('Скопируйте ссылку из поля выше.');
      }}>Копировать ссылку</button></div>}
      {feedback && <p role="status" className="workspace-members-feedback">{feedback}</p>}

      <div className="workspace-members-list">
        <h3>Ожидающие приглашения</h3>
        {invitationsQuery.isLoading && <p role="status">Загружаем приглашения…</p>}
        {invitationsQuery.isError && <p role="alert">Список приглашений недоступен: проверьте G17 RPC в staging.</p>}
        {!invitationsQuery.isLoading && !invitationsQuery.isError && invitations.length === 0 && <p>Активных приглашений нет.</p>}
        {invitations.map((invitation) => <article className="workspace-member-row" key={invitation.invitation_id}>
          <div className="workspace-member-identity"><strong>{invitation.email}</strong><span>{ROLE_LABELS[invitation.role] || invitation.role} · до {new Date(invitation.expires_at).toLocaleDateString()}</span></div>
          <span className="workspace-invitation-status">Ожидает принятия</span>
          <button type="button" className="secondary-button" disabled={revokeMutation.isPending} onClick={() => revokeMutation.mutate(invitation.invitation_id)}>Отозвать</button>
        </article>)}
      </div>

      <div className="workspace-members-list">
        <h3>Текущие участники</h3>
        {membersQuery.isLoading && <p role="status">Загружаем список участников…</p>}
        {membersQuery.isError && <p role="alert">Список недоступен. Проверьте развёртывание функции и read-only RPC в staging.</p>}
        {!membersQuery.isLoading && !membersQuery.isError && members.length === 0 && <p>Участники не найдены.</p>}
        {members.map((member) => {
          const isSelf = member.member_user_id === user?.id;
          const protectedMember = member.member_role === 'owner' || (activeWorkspace.role === 'admin' && member.member_role === 'admin');
          const disabled = protectedMember || isSelf || updateMutation.isPending;
          return <article className="workspace-member-row" key={member.member_user_id}>
            <div className="workspace-member-identity"><strong>{member.member_email || 'Email недоступен'}</strong><span>{ROLE_LABELS[member.member_role] || member.member_role} · {member.member_status === 'active' ? 'Активен' : member.member_status}</span></div>
            <label>Роль<select aria-label={`Роль участника ${member.member_email || member.member_user_id}`} value={member.member_role} disabled={disabled} onChange={(event) => updateMutation.mutate({ member, nextRole: event.target.value, nextStatus: member.member_status === 'suspended' ? 'suspended' : 'active' })}>
              {INVITE_ROLES.filter((item) => activeWorkspace.role === 'owner' || item !== 'admin').map((item) => <option key={item} value={item}>{ROLE_LABELS[item]}</option>)}
              {member.member_role === 'owner' && <option value="owner">Владелец</option>}
            </select></label>
            <button type="button" className="secondary-button" disabled={disabled} onClick={() => updateMutation.mutate({ member, nextRole: member.member_role, nextStatus: member.member_status === 'suspended' ? 'active' : 'suspended' })}>{member.member_status === 'suspended' ? 'Восстановить' : 'Приостановить'}</button>
          </article>;
        })}
      </div>
      <p className="workspace-members-footnote">Отправка email пока не настроена: ссылка создаётся вручную и показывается один раз. Истёкшие приглашения скрываются серверным запросом.</p>
    </section>
  );
}
