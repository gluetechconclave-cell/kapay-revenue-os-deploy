import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { acceptWorkspaceInvitation } from './workspaceMembershipApi';
import { useWorkspaceInviteToken } from './WorkspaceInviteTokenProvider';

export default function WorkspaceInvitePage() {
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const { token, clearToken } = useWorkspaceInviteToken();
  const [message, setMessage] = useState('');

  const mutation = useMutation({
    mutationFn: () => {
      if (!token) throw new Error('invalid_invitation');
      return acceptWorkspaceInvitation(token);
    },
    onSuccess: async () => {
      clearToken();
      await queryClient.invalidateQueries({ queryKey: ['workspace-memberships'] });
      setMessage('Приглашение принято. Доступ к рабочей области будет доступен после обновления членства.');
    },
    onError: () => {
      clearToken();
      setMessage('Не удалось принять приглашение. Ссылка недействительна, истекла, уже использована или адрес аккаунта не совпадает.');
    }
  });

  return <main className="workspace-invite-page">
    <p className="eyebrow">KAPAY Revenue OS</p>
    <h1>Приглашение в рабочую область</h1>
    <p>Для принятия приглашения войдите в аккаунт с подтверждённым email, на который оно было отправлено.</p>
    {!token && !message && <p role="alert">Ссылка приглашения отсутствует или имеет неверный формат.</p>}
    {token && <button type="button" disabled={mutation.isPending} onClick={() => mutation.mutate()}>{mutation.isPending ? 'Проверяем приглашение…' : 'Принять приглашение'}</button>}
    {message && <p role="status">{message}</p>}
    <button type="button" className="secondary-button" onClick={() => navigate('/overview')}>Вернуться в приложение</button>
  </main>;
}
