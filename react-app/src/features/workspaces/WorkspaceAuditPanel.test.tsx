import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import WorkspaceAuditPanel from './WorkspaceAuditPanel';

const state = vi.hoisted(() => ({
  activeWorkspace: { workspace_id: 'workspace-a', workspace_name: 'KAPAY', owner_user_id: 'user-a', role: 'owner' },
  can: vi.fn(() => true)
}));
const supabase = vi.hoisted(() => ({ from: vi.fn() }));
vi.mock('./WorkspaceProvider', () => ({ useWorkspace: () => state }));
vi.mock('../../integrations/supabase/client', () => ({ getSupabaseClient: () => supabase }));

function renderPanel() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } });
  return render(<QueryClientProvider client={client}><WorkspaceAuditPanel /></QueryClientProvider>);
}

describe('workspace audit rollout gates', () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllEnvs();
    state.can.mockReset();
    state.can.mockReturnValue(true);
    supabase.from.mockReset();
  });

  it('does not query the audit table while the feature flag is disabled', () => {
    vi.stubEnv('VITE_ENABLE_WORKSPACE_AUDIT_UI', 'false');
    renderPanel();
    expect(screen.getByText(/выключен до установки таблицы workspace_audit_events/)).toBeInTheDocument();
    expect(supabase.from).not.toHaveBeenCalled();
  });

  it('does not query the audit table for a role without audit access', () => {
    vi.stubEnv('VITE_ENABLE_WORKSPACE_AUDIT_UI', 'true');
    state.can.mockReturnValue(false);
    renderPanel();
    expect(screen.getByRole('alert')).toHaveTextContent('журнал аудита недоступен');
    expect(supabase.from).not.toHaveBeenCalled();
  });
});
