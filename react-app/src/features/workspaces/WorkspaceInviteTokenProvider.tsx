import { createContext, useContext, useEffect, useRef, useState, type PropsWithChildren } from 'react';
import { useLocation, useNavigate } from 'react-router-dom';
import { readInvitationToken } from './workspaceMembershipApi';

type InviteTokenContextValue = { token: string | null; clearToken: () => void };
const InviteTokenContext = createContext<InviteTokenContextValue>({ token: null, clearToken: () => undefined });

export function WorkspaceInviteTokenProvider({ children }: PropsWithChildren) {
  const location = useLocation();
  const navigate = useNavigate();
  const [token, setToken] = useState<string | null>(() => readInvitationToken(location.search));
  const cleaned = useRef(false);

  useEffect(() => {
    if (cleaned.current) return;
    cleaned.current = true;
    if (new URLSearchParams(location.search).has('token')) {
      const params = new URLSearchParams(location.search);
      params.delete('token');
      navigate({
        pathname: location.pathname,
        search: params.toString() ? `?${params.toString()}` : '',
        hash: location.hash
      }, { replace: true });
    }
  }, [location.hash, location.pathname, location.search, navigate]);

  const clearToken = () => setToken(null);
  return <InviteTokenContext.Provider value={{ token, clearToken }}>{children}</InviteTokenContext.Provider>;
}

export function useWorkspaceInviteToken() {
  return useContext(InviteTokenContext);
}
