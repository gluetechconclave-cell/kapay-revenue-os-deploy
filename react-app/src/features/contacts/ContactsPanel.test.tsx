import { render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import ContactsPanel from './ContactsPanel';

const useContacts = vi.hoisted(() => vi.fn());
const useAccounts = vi.hoisted(() => vi.fn());

vi.mock('./useContacts', () => ({ useContacts }));
vi.mock('../accounts/useAccounts', () => ({ useAccounts }));

describe('ContactsPanel', () => {
  beforeEach(() => {
    useContacts.mockReset();
    useAccounts.mockReset();
  });

  it('renders contacts with account names and contact details', () => {
    useContacts.mockReturnValue({
      data: [{
        id: 'contact-1',
        full_name: 'Alex Example',
        email: 'alex@example.test',
        phone: '+10000000000',
        job_title: 'Marketing Lead',
        account_id: 'account-1'
      }],
      isLoading: false,
      isError: false
    });
    useAccounts.mockReturnValue({
      data: [{ id: 'account-1', name: 'Example Company' }],
      isLoading: false
    });

    render(<ContactsPanel />);

    expect(screen.getByRole('heading', { name: 'Контакты CRM' })).toBeInTheDocument();
    expect(screen.getByText('Alex Example')).toBeInTheDocument();
    expect(screen.getByText('Marketing Lead')).toBeInTheDocument();
    expect(screen.getByText('alex@example.test')).toBeInTheDocument();
    expect(screen.getByText('Example Company')).toBeInTheDocument();
  });

  it('shows empty state and handles contacts without an account', () => {
    useContacts.mockReturnValue({ data: [], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [], isLoading: false });
    render(<ContactsPanel />);
    expect(screen.getByText('Контактов пока нет.')).toBeInTheDocument();
  });

  it('shows a safe error state', () => {
    useContacts.mockReturnValue({ data: undefined, isLoading: false, isError: true });
    useAccounts.mockReturnValue({ data: [], isLoading: false });
    render(<ContactsPanel />);
    expect(screen.getByRole('alert')).toHaveTextContent('Не удалось загрузить контакты');
  });
});
