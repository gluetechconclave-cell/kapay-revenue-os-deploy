import { render, screen } from '@testing-library/react';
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
  beforeEach(() => { useLeads.mockReset(); useSaveLead.mockReset(); useAccounts.mockReset(); useContacts.mockReset(); useSaveLead.mockReturnValue({ mutateAsync: vi.fn(), isPending: false }); useAccounts.mockReturnValue({ data: [] }); useContacts.mockReturnValue({ data: [] }); });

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
});
