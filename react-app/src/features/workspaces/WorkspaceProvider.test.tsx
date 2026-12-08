import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import type { ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import WorkspaceProvider, { useWorkspace } from './WorkspaceProvider';

const rpc = vi.hoisted(() => vi.fn());
vi.mock('../../integrations/supabase/client', () => ({
  getSupabaseClient: () => ({ rpc })
}));
vi.mock('../auth/AuthProvider', () => ({
  useAuth: () => ({ user: { id: 'user-a' } })
}));

const memberships = [
  {
    workspace_id: 'workspace-a',
    workspace_name: 'Personal workspace',
    workspace_kind: 'personal',
    owner_user_id: 'user-a',
    role: 'owner',
    status: 'active'
  },
  {
    workspace_id: 'workspace-b',
    workspace_name: 'KAPAY Team',
    workspace_kind: 'organization',
    owner_user_id: 'user-b',
    role: 'analyst',
    status: 'active'
  }
];

function WorkspaceProbe() {
  const { activeWorkspace, setActiveWorkspaceId } = useWorkspace();
  return (
    <section>
      <p data-testid="active-workspace">
        {activeWorkspace?.workspace_id ?? 'none'}:{activeWorkspace?.role ?? 'none'}
      </p>
      <button onClick={() => setActiveWorkspaceId('workspace-b')}>Switch to member workspace</button>
      <button onClick={() => setActiveWorkspaceId('workspace-foreign')}>Attempt foreign workspace</button>
    </section>
  );
}

function renderProvider(children: ReactNode = <div>Business modules</div>) {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } }
  });
  const view = render(
    <QueryClientProvider client={queryClient}>
      <MemoryRouter initialEntries={['/overview']}>
        <WorkspaceProvider>{children}</WorkspaceProvider>
      </MemoryRouter>
    </QueryClientProvider>
  );
  return { ...view, queryClient };
}

describe('WorkspaceProvider rollout gate', () => {
  beforeEach(() => {
    vi.stubEnv('VITE_ENABLE_WORKSPACES', 'false');
    vi.stubEnv('VITE_ENABLE_TENANT_DATA', 'false');
    rpc.mockReset();
    rpc.mockResolvedValue({ data: memberships, error: null });
  });

  afterEach(() => {
    cleanup();
    vi.unstubAllEnvs();
  });

  it('preserves legacy mode while workspace rollout is disabled', () => {
    renderProvider();
    expect(screen.getByText('Business modules')).toBeInTheDocument();
    expect(rpc).not.toHaveBeenCalled();
  });

  it('loads the current user memberships but blocks business modules before data isolation', async () => {
    vi.stubEnv('VITE_ENABLE_WORKSPACES', 'true');
    renderProvider();

    expect(await screen.findByRole('heading', { name: 'Контекст рабочей области подключён' })).toBeInTheDocument();
    expect(screen.queryByText('Business modules')).not.toBeInTheDocument();
    expect(screen.getByRole('option', { name: 'KAPAY Team · analyst' })).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText('Рабочая область'), { target: { value: 'workspace-b' } });
    await waitFor(() => expect(screen.getByRole('combobox')).toHaveValue('workspace-b'));
  });

  it('clears cached tenant data when switching between memberships but preserves membership cache', async () => {
    vi.stubEnv('VITE_ENABLE_WORKSPACES', 'true');
    vi.stubEnv('VITE_ENABLE_TENANT_DATA', 'true');
    const { queryClient } = renderProvider(<WorkspaceProbe />);
    queryClient.setQueryData(['accounts', 'user-a', 'workspace-a'], [{ id: 'account-a' }]);
    queryClient.setQueryData(['accounts', 'user-a', 'workspace-b'], [{ id: 'account-b' }]);
    queryClient.setQueryData(['workspace-memberships', 'user-a'], memberships);

    expect(await screen.findByTestId('active-workspace')).toHaveTextContent('workspace-a:owner');
    fireEvent.click(screen.getByRole('button', { name: 'Switch to member workspace' }));

    await waitFor(() => expect(screen.getByTestId('active-workspace')).toHaveTextContent('workspace-b:analyst'));
    await waitFor(() => {
      expect(queryClient.getQueryData(['accounts', 'user-a', 'workspace-a'])).toBeUndefined();
      expect(queryClient.getQueryData(['accounts', 'user-a', 'workspace-b'])).toBeUndefined();
    });
    expect(queryClient.getQueryData(['workspace-memberships', 'user-a'])).toEqual(memberships);
  });

  it('ignores a workspace selection for which the user has no active membership', async () => {
    vi.stubEnv('VITE_ENABLE_WORKSPACES', 'true');
    vi.stubEnv('VITE_ENABLE_TENANT_DATA', 'true');
    renderProvider(<WorkspaceProbe />);

    expect(await screen.findByTestId('active-workspace')).toHaveTextContent('workspace-a:owner');
    fireEvent.click(screen.getByRole('button', { name: 'Attempt foreign workspace' }));
    await waitFor(() => expect(screen.getByTestId('active-workspace')).toHaveTextContent('workspace-a:owner'));
    expect(screen.getByTestId('active-workspace')).not.toHaveTextContent('workspace-foreign');
  });

  it('renders business modules only when both workspace and tenant-data flags are enabled', async () => {
    vi.stubEnv('VITE_ENABLE_WORKSPACES', 'true');
    vi.stubEnv('VITE_ENABLE_TENANT_DATA', 'true');
    renderProvider();

    await waitFor(() => expect(screen.getByText('Business modules')).toBeInTheDocument());
    expect(rpc).toHaveBeenCalledWith('get_my_workspace_memberships');
  });

  it('fails closed when membership lookup fails', async () => {
    vi.stubEnv('VITE_ENABLE_WORKSPACES', 'true');
    rpc.mockResolvedValue({ data: null, error: new Error('RPC unavailable') });
    renderProvider();

    expect(await screen.findByRole('heading', { name: 'Рабочие области пока недоступны' })).toBeInTheDocument();
    expect(screen.queryByText('Business modules')).not.toBeInTheDocument();
  });
});
