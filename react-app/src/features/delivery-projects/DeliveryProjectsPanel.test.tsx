import { render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import DeliveryProjectsPanel from './DeliveryProjectsPanel';

const useDeliveryProjects = vi.hoisted(() => vi.fn());
const useAccounts = vi.hoisted(() => vi.fn());\nconst useSaveDeliveryProject = vi.hoisted(() => vi.fn());\nconst useOpportunities = vi.hoisted(() => vi.fn());
vi.mock('./useDeliveryProjects', () => ({ useDeliveryProjects, useSaveDeliveryProject }));
vi.mock('../accounts/useAccounts', () => ({ useAccounts }));\nvi.mock('../opportunities/useOpportunities', () => ({ useOpportunities }));

describe('DeliveryProjectsPanel', () => {
  beforeEach(() => { useDeliveryProjects.mockReset(); useAccounts.mockReset(); useSaveDeliveryProject.mockReset(); useOpportunities.mockReset(); useSaveDeliveryProject.mockReturnValue({ mutateAsync: vi.fn(), isPending: false }); useOpportunities.mockReturnValue({ data: [] }); });

  it('renders project and account information', () => {
    useDeliveryProjects.mockReturnValue({
      data: [{ id: 'project-1', name: 'Client onboarding', status: 'active', start_date: '2026-12-01', end_date: '2027-01-01', account_id: 'account-1' }],
      isLoading: false,
      isError: false
    });
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company' }] });
    render(<DeliveryProjectsPanel directionId="dir-1" />);
    expect(useDeliveryProjects).toHaveBeenCalledWith('dir-1');
    expect(screen.getByText('Client onboarding')).toBeInTheDocument();
    expect(screen.getByText('Example Company')).toBeInTheDocument();
    expect(screen.getByText('В работе')).toBeInTheDocument();
    expect(screen.getByText('2027-01-01')).toBeInTheDocument();
  });

  it('shows safe empty state', () => {
    useDeliveryProjects.mockReturnValue({ data: [], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [] });
    render(<DeliveryProjectsPanel directionId="dir-1" />);
    expect(screen.getByText('Нет доступных проектов для выбранного направления.')).toBeInTheDocument();
  });
});
