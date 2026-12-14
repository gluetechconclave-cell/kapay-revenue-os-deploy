import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import ContactsPanel from './ContactsPanel';

const useWorkspace = vi.hoisted(() => vi.fn());
const useContacts = vi.hoisted(() => vi.fn());
const useAccounts = vi.hoisted(() => vi.fn());
const mutateAsync = vi.hoisted(() => vi.fn());
const useSaveContact = vi.hoisted(() => vi.fn());
vi.mock('./useContacts', () => ({ useContacts, useSaveContact }));
vi.mock('../workspaces/WorkspaceProvider', () => ({ useWorkspace }));
vi.mock('../accounts/useAccounts', () => ({ useAccounts }));

describe('ContactsPanel', () => {
  beforeEach(() => { useWorkspace.mockReset(); useWorkspace.mockReturnValue({ enabled: true, tenantDataReady: true, activeWorkspace: { role: 'owner' } }); useContacts.mockReset(); useAccounts.mockReset(); useSaveContact.mockReset(); mutateAsync.mockReset(); useSaveContact.mockReturnValue({ mutateAsync, isPending: false }); });
  it('keeps the contact PII panel closed before tenant data is ready', () => {
    useWorkspace.mockReturnValue({ enabled: false, tenantDataReady: false, activeWorkspace: null });
    useContacts.mockReturnValue({ data: undefined, isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [], isLoading: false });
    render(<ContactsPanel />);
    expect(screen.getByRole('status')).toHaveTextContent('Доступ к контактам закрыт');
    expect(screen.queryByRole('button', { name: 'Добавить контакт' })).not.toBeInTheDocument();
  });

  it('hides contact PII from analyst and finance viewer roles', () => {
    useWorkspace.mockReturnValue({ enabled: true, tenantDataReady: true, activeWorkspace: { role: 'analyst' } });
    useContacts.mockReturnValue({ data: [{ id: 'contact-1', full_name: 'Private Person', email: 'private@example.test' }], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [], isLoading: false });
    render(<ContactsPanel />);
    expect(screen.getByRole('status')).toHaveTextContent('Доступ к персональным данным контактов');
    expect(screen.queryByText('Private Person')).not.toBeInTheDocument();
    expect(screen.queryByText('private@example.test')).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Добавить контакт' })).not.toBeInTheDocument();
  });

  it('renders contacts with account names and contact details', () => {
    useContacts.mockReturnValue({ data: [{ id: 'contact-1', full_name: 'Alex Example', email: 'alex@example.test', phone: '+10000000000', job_title: 'Marketing Lead', account_id: 'account-1', notes: 'PRIVATE CONTACT NOTE MUST NOT BE RENDERED' }], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company' }], isLoading: false });
    render(<ContactsPanel />);
    expect(screen.getByRole('heading', { name: 'Контакты CRM' })).toBeInTheDocument();
    expect(screen.getByText('Alex Example')).toBeInTheDocument();
    expect(screen.getByText('Marketing Lead')).toBeInTheDocument();
    expect(screen.getByText('alex@example.test')).toBeInTheDocument();
    expect(screen.getByText('Example Company')).toBeInTheDocument();
    expect(screen.queryByText('PRIVATE CONTACT NOTE MUST NOT BE RENDERED')).not.toBeInTheDocument();
    expect(screen.queryByLabelText('Заметки')).not.toBeInTheDocument();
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
});
