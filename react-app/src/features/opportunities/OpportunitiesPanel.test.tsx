import { render, screen } from '@testing-library/react';

const workspaceState = vi.hoisted(() => ({ enabled: false, tenantDataReady: false, operatorAssignmentReady: false, can: vi.fn((permission: string) => !permission) }));
vi.mock('../workspaces/WorkspaceProvider', () => ({ useWorkspace: () => workspaceState }));
import { beforeEach, describe, expect, it, vi } from 'vitest';
import OpportunitiesPanel from './OpportunitiesPanel';

const useOpportunities = vi.hoisted(() => vi.fn());
const useAccounts = vi.hoisted(() => vi.fn());
const useContacts = vi.hoisted(() => vi.fn());
const useSaveOpportunity = vi.hoisted(() => vi.fn());
vi.mock('./useOpportunities', () => ({ useOpportunities, useSaveOpportunity }));
vi.mock('../accounts/useAccounts', () => ({ useAccounts }));
vi.mock('../contacts/useContacts', () => ({ useContacts }));

describe('OpportunitiesPanel', () => {
  beforeEach(() => { workspaceState.enabled = false; workspaceState.tenantDataReady = false; workspaceState.operatorAssignmentReady = false; workspaceState.can.mockReset(); workspaceState.can.mockReturnValue(false);
    useOpportunities.mockReset();
    useAccounts.mockReset();
    useContacts.mockReset();
    useSaveOpportunity.mockReset();
    useContacts.mockReturnValue({ data: [] });
    useSaveOpportunity.mockReturnValue({ mutateAsync: vi.fn(), isPending: false });
  });

  it('renders opportunity values and account association', () => {
    useOpportunities.mockReturnValue({
      data: [{
        id: 'opp-1', title: 'Annual subscription', stage: 'proposal', amount: 12500,
        currency: 'USD', probability: 60, expected_close_date: '2026-12-30', account_id: 'account-1'
      }],
      isLoading: false,
      isError: false
    });
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company' }] });
    render(<OpportunitiesPanel directionId="dir-1" />);
    expect(useOpportunities).toHaveBeenCalledWith('dir-1');
    expect(screen.getByRole('heading', { name: 'Сделки' })).toBeInTheDocument();
    expect(screen.getByText('Annual subscription')).toBeInTheDocument();
    expect(screen.getByText('Example Company')).toBeInTheDocument();
    expect(screen.getByText('Предложение')).toBeInTheDocument();
    expect(screen.getByText(/12\s?500\s?USD/)).toBeInTheDocument();
    expect(screen.getByText('60%')).toBeInTheDocument();
  });

  it('shows a privacy-safe empty state', () => {
    useOpportunities.mockReturnValue({ data: [], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [] });
    render(<OpportunitiesPanel directionId="dir-1" />);
    expect(screen.getByText('Нет доступных сделок для выбранного направления.')).toBeInTheDocument();
  });
  it('keeps operators read-only until opportunity assignment semantics are approved', () => {
    workspaceState.enabled = true;
    workspaceState.tenantDataReady = true;
    workspaceState.operatorAssignmentReady = true;
    workspaceState.operatorAssignmentReady = false;
    workspaceState.can.mockImplementation(permission => permission === 'sales.write.assigned');
    useOpportunities.mockReturnValue({ data: [{ id: 'opp-1', title: 'Owned opportunity', stage: 'new', amount: 100, currency: 'USD', probability: 10, expected_close_date: null, account_id: 'account-1', contact_id: null, owner_id: 'user-a', notes: null }], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company' }] });
    render(<OpportunitiesPanel directionId="dir-1" />);
    expect(screen.queryByRole('button', { name: 'Добавить сделку' })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Изменить' })).not.toBeInTheDocument();
  }); 
  it('enables operator edits only after tenant-data assignment policies are ready', () => {
    workspaceState.enabled = true;
    workspaceState.tenantDataReady = true;
    workspaceState.operatorAssignmentReady = true;
    workspaceState.can.mockImplementation(permission => permission === 'sales.write.assigned');
    useOpportunities.mockReturnValue({ data: [{ id: 'opp-assigned', title: 'Owned opportunity', stage: 'new', amount: 100, currency: 'USD', probability: 10, expected_close_date: null, account_id: 'account-1', contact_id: null, owner_id: 'user-a', notes: null }], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company' }] });
    render(<OpportunitiesPanel directionId="dir-1" />);
    expect(screen.queryByRole('button', { name: 'Добавить сделку' })).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Изменить' })).toBeInTheDocument();
  });

});
