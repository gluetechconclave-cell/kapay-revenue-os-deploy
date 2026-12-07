import { render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import AccountsPanel from './AccountsPanel';

const useAccounts = vi.hoisted(() => vi.fn());

vi.mock('./useAccounts', () => ({
  useAccounts
}));

describe('AccountsPanel', () => {
  beforeEach(() => {
    useAccounts.mockReset();
  });

  it('renders company records and readable statuses', () => {
    useAccounts.mockReturnValue({
      data: [{
        id: 'account-1',
        name: 'Example Company',
        industry: 'Technology',
        company_size: '11-50',
        city: 'Jakarta',
        country: 'Indonesia',
        status: 'active'
      }],
      isLoading: false,
      isError: false
    });

    render(<AccountsPanel />);

    expect(screen.getByRole('heading', { name: 'Компании CRM' })).toBeInTheDocument();
    expect(screen.getByText('Example Company')).toBeInTheDocument();
    expect(screen.getByText('Technology')).toBeInTheDocument();
    expect(screen.getByText('Активный')).toBeInTheDocument();
    expect(screen.getByText('Jakarta, Indonesia')).toBeInTheDocument();
  });

  it('renders an empty state', () => {
    useAccounts.mockReturnValue({ data: [], isLoading: false, isError: false });
    render(<AccountsPanel />);
    expect(screen.getByText('Компаний пока нет.')).toBeInTheDocument();
  });

  it('renders a safe error state', () => {
    useAccounts.mockReturnValue({ data: undefined, isLoading: false, isError: true });
    render(<AccountsPanel />);
    expect(screen.getByRole('alert')).toHaveTextContent('Не удалось загрузить компании');
  });
});
