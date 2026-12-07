import { render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import LeadsPanel from './LeadsPanel';

const useDirections = vi.hoisted(() => vi.fn());
const useLeads = vi.hoisted(() => vi.fn());

vi.mock('../directions/useDirections', () => ({ useDirections }));
vi.mock('./useLeads', () => ({ useLeads }));

describe('LeadsPanel', () => {
  beforeEach(() => {
    useDirections.mockReset();
    useLeads.mockReset();
  });

  it('filters leads by the first available direction and renders status', () => {
    useDirections.mockReturnValue({
      data: [{ id: 'dir-1', code: 'DIR-01', name: 'Marketing' }],
      isLoading: false,
      isError: false
    });
    useLeads.mockReturnValue({
      data: [{
        id: 'lead-1',
        title: 'Inbound opportunity',
        status: 'qualified',
        source: 'Website',
        score: 85,
        created_at: '2026-12-01T00:00:00Z'
      }],
      isLoading: false,
      isError: false
    });

    render(<LeadsPanel />);

    expect(useLeads).toHaveBeenCalledWith('dir-1');
    expect(screen.getByRole('heading', { name: 'Лиды и сделки' })).toBeInTheDocument();
    expect(screen.getByText('Inbound opportunity')).toBeInTheDocument();
    expect(screen.getByText('Квалифицирована')).toBeInTheDocument();
    expect(screen.getByText('85')).toBeInTheDocument();
  });

  it('shows an empty state when a direction has no leads', () => {
    useDirections.mockReturnValue({
      data: [{ id: 'dir-1', code: 'DIR-01', name: 'Marketing' }],
      isLoading: false,
      isError: false
    });
    useLeads.mockReturnValue({ data: [], isLoading: false, isError: false });

    render(<LeadsPanel />);

    expect(screen.getByText('Нет доступных лидов для выбранного направления.')).toBeInTheDocument();
  });

  it('shows a safe access error', () => {
    useDirections.mockReturnValue({
      data: [{ id: 'dir-1', code: 'DIR-01', name: 'Marketing' }],
      isLoading: false,
      isError: false
    });
    useLeads.mockReturnValue({ data: undefined, isLoading: false, isError: true });

    render(<LeadsPanel />);

    expect(screen.getByRole('alert')).toHaveTextContent('Нет доступа к лидам выбранного направления');
  });
});
