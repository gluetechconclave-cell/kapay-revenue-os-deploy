import { render, screen } from '@testing-library/react';

const workspaceState = vi.hoisted(() => ({ enabled: false, tenantDataReady: false, operatorAssignmentReady: false, can: vi.fn((permission: string) => !permission) }));
vi.mock('../workspaces/WorkspaceProvider', () => ({ useWorkspace: () => workspaceState }));
import { beforeEach, describe, expect, it, vi } from 'vitest';
import LeadsPanel from './LeadsPanel';

const useLeads = vi.hoisted(() => vi.fn());
const useSaveLead = vi.hoisted(() => vi.fn());
const useAccounts = vi.hoisted(() => vi.fn());
const useContacts = vi.hoisted(() => vi.fn());
vi.mock('./useLeads', () => ({ useLeads, useSaveLead }));
vi.mock('../accounts/useAccounts', () => ({ useAccounts }));
vi.mock('../contacts/useContacts', () => ({ useContacts }));

describe('LeadsPanel', () => {
  beforeEach(() => { workspaceState.enabled = false; workspaceState.tenantDataReady = false; workspaceState.operatorAssignmentReady = false; workspaceState.can.mockReset(); workspaceState.can.mockReturnValue(false); useLeads.mockReset(); useSaveLead.mockReset(); useAccounts.mockReset(); useContacts.mockReset(); useSaveLead.mockReturnValue({ mutateAsync: vi.fn(), isPending: false }); useAccounts.mockReturnValue({ data: [] }); useContacts.mockReturnValue({ data: [] }); });

  it('renders leads and status for the selected direction', () => {
    useLeads.mockReturnValue({
      data: [{ id: 'lead-1', title: 'Inbound opportunity', status: 'qualified', source: 'Website', score: 85, created_at: '2026-12-01T00:00:00Z' }],
      isLoading: false,
      isError: false
    });
    render(<LeadsPanel directionId="dir-1" />);
    expect(useLeads).toHaveBeenCalledWith('dir-1');
    expect(screen.getByRole('heading', { name: 'Лиды' })).toBeInTheDocument();
    expect(screen.getByText('Inbound opportunity')).toBeInTheDocument();
    expect(screen.getByText('Квалифицирована')).toBeInTheDocument();
    expect(screen.getByText('85')).toBeInTheDocument();
  });

  it('shows a privacy-safe empty state', () => {
    useLeads.mockReturnValue({ data: [], isLoading: false, isError: false });
    render(<LeadsPanel directionId="dir-1" />);
    expect(screen.getByText('Нет доступных лидов для выбранного направления.')).toBeInTheDocument();
  });

  it('shows a safe access error', () => {
    useLeads.mockReturnValue({ data: undefined, isLoading: false, isError: true });
    render(<LeadsPanel directionId="dir-1" />);
    expect(screen.getByRole('alert')).toHaveTextContent('Нет доступа к лидам выбранного направления');
  });
  it('keeps operators read-only in CRM sales until explicit assignment mapping is enabled', () => {
    workspaceState.enabled = true;
    workspaceState.tenantDataReady = true;
    workspaceState.operatorAssignmentReady = true;
    workspaceState.operatorAssignmentReady = false;
    workspaceState.can.mockImplementation(permission => permission === 'sales.write.assigned');
    useLeads.mockReturnValue({ data: [{ id: 'lead-1', title: 'Owned lead', status: 'new', source: null, score: null, created_at: '2026-12-01T00:00:00Z', account_id: null, contact_id: null, owner_id: 'user-a', notes: null }], isLoading: false, isError: false });
    render(<LeadsPanel directionId="dir-1" />);
    expect(screen.queryByRole('button', { name: 'Добавить лид' })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Изменить' })).not.toBeInTheDocument();
  });
  it('enables operator edits only after tenant-data assignment policies are ready', () => {
    workspaceState.enabled = true;
    workspaceState.tenantDataReady = true;
    workspaceState.operatorAssignmentReady = true;
    workspaceState.can.mockImplementation(permission => permission === 'sales.write.assigned');
    useLeads.mockReturnValue({ data: [{ id: 'lead-assigned', title: 'Owned lead', status: 'new', source: null, score: null, created_at: '2026-12-01T00:00:00Z', account_id: null, contact_id: null, owner_id: 'user-a', notes: null }], isLoading: false, isError: false });
    render(<LeadsPanel directionId="dir-1" />);
    expect(screen.queryByRole('button', { name: 'Добавить лид' })).not.toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Изменить' })).toBeInTheDocument();
  });

});
