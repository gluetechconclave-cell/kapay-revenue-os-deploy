import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const workspaceState = vi.hoisted(() => ({
  enabled: false,
  memberships: [] as Array<{ workspace_id: string; workspace_name: string; role: string }>,
  activeWorkspace: null as null | { workspace_id: string; workspace_name: string; role: string },
  setActiveWorkspaceId: vi.fn(),\n  can: vi.fn(() => false)
}));

vi.mock('./features/workspaces/WorkspaceProvider', () => ({
  useWorkspace: () => workspaceState
}));
vi.mock('./features/directions/DirectionsPanel', () => ({ default: () => null }));
vi.mock('./features/accounts/AccountsPanel', () => ({ default: () => null }));
vi.mock('./features/contacts/ContactsPanel', () => ({ default: () => null }));
vi.mock('./features/sales/SalesWorkspace', () => ({ default: () => null }));
vi.mock('./features/operations/OperationsWorkspace', () => ({ default: () => null }));
vi.mock('./features/monetization/MonetizationWorkspace', () => ({ default: () => null }));
vi.mock('./features/analytics/AnalyticsWorkspace', () => ({ default: () => null }));

import App from './App';

describe('React foundation navigation', () => {
  beforeEach(() => {
    workspaceState.enabled = false;
    workspaceState.memberships = [];
    workspaceState.activeWorkspace = null;
    workspaceState.setActiveWorkspaceId.mockClear();\n    workspaceState.can.mockReset();\n    workspaceState.can.mockReturnValue(false);
  });

  afterEach(() => cleanup());

  it('renders all six top-level categories', () => {
    render(<MemoryRouter initialEntries={['/overview']}><App /></MemoryRouter>);
    for (const label of ['Обзор', 'CRM', 'Продажи', 'Операции', 'Монетизация', 'Аналитика']) {
      expect(screen.getByRole('link', { name: label })).toBeInTheDocument();
    }
  });

  it('opens the selected category workspace', () => {
    render(<MemoryRouter initialEntries={['/monetization']}><App /></MemoryRouter>);
    expect(screen.getByRole('heading', { name: 'Монетизация' })).toBeInTheDocument();
  });

  it('shows a workspace selector when workspace context is enabled', () => {
    workspaceState.enabled = true;
    workspaceState.memberships = [
      { workspace_id: 'workspace-a', workspace_name: 'Personal workspace', role: 'owner' },
      { workspace_id: 'workspace-b', workspace_name: 'KAPAY Team', role: 'analyst' }
    ];
    workspaceState.activeWorkspace = workspaceState.memberships[0];

    render(<MemoryRouter initialEntries={['/overview']}><App /></MemoryRouter>);
    const selector = screen.getByLabelText('Рабочая область');
    expect(selector).toHaveValue('workspace-a');
    fireEvent.change(selector, { target: { value: 'workspace-b' } });
    expect(workspaceState.setActiveWorkspaceId).toHaveBeenCalledWith('workspace-b');
  });
});
