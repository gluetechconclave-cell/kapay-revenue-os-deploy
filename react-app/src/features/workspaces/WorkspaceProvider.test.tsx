import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import WorkspaceProvider from './WorkspaceProvider';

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

function renderProvider() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } }
  });
  return render(
    <QueryClientProvider client={queryClient}>
      <MemoryRouter initialEntries={['/overview']}>
        <WorkspaceProvider><div>Business modules</div></WorkspaceProvider>
      </MemoryRouter>
    </QueryClientProvider>
  );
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
