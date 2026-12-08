import { fireEvent, render, screen, waitFor } from '@testing-library/react';

const workspaceState = vi.hoisted(() => ({ enabled: false, operatorAssignmentReady: false, can: vi.fn((permission: string) => permission === '__none__') }));
vi.mock('../workspaces/WorkspaceProvider', () => ({ useWorkspace: () => workspaceState }));
import { beforeEach, describe, expect, it, vi } from 'vitest';
import AccountsPanel from './AccountsPanel';

const useAccounts = vi.hoisted(() => vi.fn());
const mutateAsync = vi.hoisted(() => vi.fn());
const useSaveAccount = vi.hoisted(() => vi.fn());
vi.mock('./useAccounts', () => ({ useAccounts, useSaveAccount }));

describe('AccountsPanel', () => {
  beforeEach(() => { workspaceState.enabled = false; workspaceState.operatorAssignmentReady = false; workspaceState.can.mockReset(); workspaceState.can.mockReturnValue(false); useAccounts.mockReset(); useSaveAccount.mockReset(); mutateAsync.mockReset(); useSaveAccount.mockReturnValue({ mutateAsync, isPending: false }); });
  it('renders company records and readable statuses', () => {
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company', industry: 'Technology', company_size: '11-50', city: 'Jakarta', country: 'Indonesia', status: 'active', website: null, notes: null }], isLoading: false, isError: false });
    render(<AccountsPanel />);
    expect(screen.getByRole('heading', { name: 'Компании CRM' })).toBeInTheDocument();
    expect(screen.getByText('Example Company')).toBeInTheDocument();
    expect(screen.getByText('Technology')).toBeInTheDocument();
    expect(screen.getByText('Активный')).toBeInTheDocument();
    expect(screen.getByText('Jakarta, Indonesia')).toBeInTheDocument();
  });
  it('renders an empty state and opens create form', () => {
    useAccounts.mockReturnValue({ data: [], isLoading: false, isError: false });
    render(<AccountsPanel />);
    expect(screen.getByText('Компаний пока нет.')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: 'Добавить компанию' }));
    expect(screen.getByRole('dialog')).toBeInTheDocument();
    expect(screen.getByLabelText(/Название/)).toBeInTheDocument();
  });
  it('submits a new company and normalizes optional fields', async () => {
    useAccounts.mockReturnValue({ data: [], isLoading: false, isError: false });
    mutateAsync.mockResolvedValue({ id: 'new-account' });
    render(<AccountsPanel />);
    fireEvent.click(screen.getByRole('button', { name: 'Добавить компанию' }));
    fireEvent.change(screen.getByLabelText(/Название/), { target: { value: '  Acme  ' } });
    fireEvent.change(screen.getByLabelText('Отрасль'), { target: { value: 'SaaS' } });
    fireEvent.click(screen.getByRole('button', { name: 'Сохранить' }));
    await waitFor(() => expect(mutateAsync).toHaveBeenCalledWith({ values: expect.objectContaining({ name: 'Acme', industry: 'SaaS', website: null }) }));
    await waitFor(() => expect(screen.queryByRole('dialog')).not.toBeInTheDocument());
  });
  it('renders a safe read error state', () => {
    useAccounts.mockReturnValue({ data: undefined, isLoading: false, isError: true });
    render(<AccountsPanel />);
    expect(screen.getByRole('alert')).toHaveTextContent('Не удалось загрузить компании');
  });
  it('hides create and edit controls from workspace members without crm.write', () => {
    workspaceState.enabled = true;
    workspaceState.can.mockReturnValue(false);
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company', industry: null, company_size: null, city: null, country: null, status: 'active', website: null, notes: null }], isLoading: false, isError: false });
    render(<AccountsPanel />);
    expect(screen.queryByRole('button', { name: 'Добавить компанию' })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Редактировать Example Company' })).not.toBeInTheDocument();
  });
  it('does not treat created_by as an operator assignment for company edits', () => {
    workspaceState.enabled = true;
    workspaceState.operatorAssignmentReady = true;
    workspaceState.can.mockImplementation(permission => permission === 'crm.write.assigned');
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company', industry: null, company_size: null, city: null, country: null, status: 'active', website: null, notes: null }], isLoading: false, isError: false });
    render(<AccountsPanel />);
    expect(screen.queryByRole('button', { name: 'Редактировать Example Company' })).not.toBeInTheDocument();
  });
});
