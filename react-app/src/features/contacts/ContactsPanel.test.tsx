import { fireEvent, render, screen, waitFor } from '@testing-library/react';

const workspaceState = vi.hoisted(() => ({ enabled: false, operatorAssignmentReady: false, can: vi.fn((permission: string) => permission === '__none__') }));
vi.mock('../workspaces/WorkspaceProvider', () => ({ useWorkspace: () => workspaceState }));
import { beforeEach, describe, expect, it, vi } from 'vitest';
import ContactsPanel from './ContactsPanel';

const useContacts = vi.hoisted(() => vi.fn());
const useAccounts = vi.hoisted(() => vi.fn());
const mutateAsync = vi.hoisted(() => vi.fn());
const useSaveContact = vi.hoisted(() => vi.fn());
vi.mock('./useContacts', () => ({ useContacts, useSaveContact }));
vi.mock('../accounts/useAccounts', () => ({ useAccounts }));

describe('ContactsPanel', () => {
  beforeEach(() => { workspaceState.enabled = false; workspaceState.operatorAssignmentReady = false; workspaceState.can.mockReset(); workspaceState.can.mockReturnValue(false); useContacts.mockReset(); useAccounts.mockReset(); useSaveContact.mockReset(); mutateAsync.mockReset(); useSaveContact.mockReturnValue({ mutateAsync, isPending: false }); });
  it('renders contacts with account names and contact details', () => {
    useContacts.mockReturnValue({ data: [{ id: 'contact-1', full_name: 'Alex Example', email: 'alex@example.test', phone: '+10000000000', job_title: 'Marketing Lead', account_id: 'account-1', notes: null }], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company' }], isLoading: false });
    render(<ContactsPanel />);
    expect(screen.getByRole('heading', { name: 'Контакты CRM' })).toBeInTheDocument();
    expect(screen.getByText('Alex Example')).toBeInTheDocument();
    expect(screen.getByText('Marketing Lead')).toBeInTheDocument();
    expect(screen.getByText('alex@example.test')).toBeInTheDocument();
    expect(screen.getByText('Example Company')).toBeInTheDocument();
  });
  it('opens and submits a contact with its company relationship', async () => {
    useContacts.mockReturnValue({ data: [], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company' }], isLoading: false });
    mutateAsync.mockResolvedValue({ id: 'new-contact' });
    render(<ContactsPanel />);
    fireEvent.click(screen.getByRole('button', { name: 'Добавить контакт' }));
    fireEvent.change(screen.getByLabelText(/ФИО/), { target: { value: ' Alex Example ' } });
    fireEvent.change(screen.getByLabelText('Email'), { target: { value: 'alex@example.test' } });
    fireEvent.change(screen.getByLabelText('Компания'), { target: { value: 'account-1' } });
    fireEvent.click(screen.getByRole('button', { name: 'Сохранить' }));
    await waitFor(() => expect(mutateAsync).toHaveBeenCalledWith({ values: expect.objectContaining({ full_name: 'Alex Example', account_id: 'account-1', email: 'alex@example.test' }) }));
    await waitFor(() => expect(screen.queryByRole('dialog')).not.toBeInTheDocument());
  });
  it('shows a safe error state', () => {
    useContacts.mockReturnValue({ data: undefined, isLoading: false, isError: true });
    useAccounts.mockReturnValue({ data: [], isLoading: false });
    render(<ContactsPanel />);
    expect(screen.getByRole('alert')).toHaveTextContent('Не удалось загрузить контакты');
  });
  it('hides contact mutation controls from workspace members without crm.write', () => {
    workspaceState.enabled = true;
    workspaceState.can.mockReturnValue(false);
    useContacts.mockReturnValue({ data: [{ id: 'contact-1', full_name: 'Alex Example', email: null, phone: null, job_title: null, account_id: null, notes: null }], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [], isLoading: false });
    render(<ContactsPanel />);
    expect(screen.queryByRole('button', { name: 'Добавить контакт' })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Редактировать Alex Example' })).not.toBeInTheDocument();
  });
  it('does not treat created_by as an operator assignment for contact edits', () => {
    workspaceState.enabled = true;
    workspaceState.operatorAssignmentReady = true;
    workspaceState.can.mockImplementation(permission => permission === 'crm.write.assigned');
    useContacts.mockReturnValue({ data: [{ id: 'contact-1', full_name: 'Alex Example', email: null, phone: null, job_title: null, account_id: null, notes: null }], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [], isLoading: false });
    render(<ContactsPanel />);
    expect(screen.queryByRole('button', { name: 'Редактировать Alex Example' })).not.toBeInTheDocument();
  });
});
