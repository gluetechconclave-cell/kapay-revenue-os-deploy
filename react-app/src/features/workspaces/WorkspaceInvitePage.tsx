import { useEffect, useRef, useState } from 'react';
import { useNavigate, useLocation } from 'react-router-dom';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { acceptWorkspaceInvitation, readInvitationToken } from './workspaceMembershipApi';

export default function WorkspaceInvitePage() {
  const location = useLocation();
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const tokenRef = useRef<string | null>(readInvitationToken(location.search));
  const [token, setToken] = useState<string | null>(tokenRef.current);
  const [message, setMessage] = useState('');
  const cleaned = useRef(false);

  useEffect(() => {
    if (cleaned.current) return;
    cleaned.current = true;
    if (location.search) navigate('/workspace-invite', { replace: true });
  }, [location.search, navigate]);

  const mutation = useMutation({
    mutationFn: () => {
      if (!token) throw new Error('invalid_invitation');
      return acceptWorkspaceInvitation(token);
    },
    onSuccess: async () => {
      setToken(null);
      tokenRef.current = null;
      await queryClient.invalidateQueries({ queryKey: ['workspace-memberships'] });
      setMessage('Приглашение принято. Доступ к рабочей области будет доступен после обновления членства.');
    },
    onError: () => {
      setToken(null);
      tokenRef.current = null;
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
