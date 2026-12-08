import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import WorkspaceMembersPanel from './WorkspaceMembersPanel';

const state = vi.hoisted(() => ({
  activeWorkspace: { workspace_id: 'workspace-a', workspace_name: 'KAPAY', owner_user_id: 'user-a', role: 'owner' },
  can: vi.fn(() => true)
}));
const list = vi.hoisted(() => vi.fn());
vi.mock('./WorkspaceProvider', () => ({ useWorkspace: () => state }));
vi.mock('../auth/AuthProvider', () => ({ useAuth: () => ({ user: { id: 'user-a' } }) }));
vi.mock('./workspaceMembershipApi', () => ({
  listWorkspaceMembers: list,
  inviteWorkspaceMember: vi.fn(),
  isValidInvitationEmail: vi.fn(() => true),
  updateWorkspaceMember: vi.fn()
}));

function renderPanel() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(<QueryClientProvider client={client}><WorkspaceMembersPanel /></QueryClientProvider>);
}

describe('workspace member management rollout', () => {
  afterEach(() => { cleanup(); vi.unstubAllEnvs(); list.mockReset(); state.can.mockReset(); state.can.mockReturnValue(true); });

  it('does not call the backend while the UI rollout flag is disabled', () => {
    vi.stubEnv('VITE_ENABLE_WORKSPACE_MEMBERSHIP_UI', 'false');
    renderPanel();
    expect(screen.getByText(/выключен до установки и проверки G15\/G16 SQL/)).toBeInTheDocument();
    expect(list).not.toHaveBeenCalled();
  });

  it('fails closed for roles without members.manage', () => {
    vi.stubEnv('VITE_ENABLE_WORKSPACE_MEMBERSHIP_UI', 'true');
    state.can.mockReturnValue(false);
    renderPanel();
    expect(screen.getByRole('alert')).toHaveTextContent('только владельцу или администратору');
    expect(list).not.toHaveBeenCalled();
  });
});
