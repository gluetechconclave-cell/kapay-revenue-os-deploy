import { fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import AnalyticsWorkspace from './AnalyticsWorkspace';

const useDirections = vi.hoisted(() => vi.fn());
const queryResults = vi.hoisted(() => ({ current: null as unknown }));
const queryKeys = vi.hoisted(() => [] as unknown[][]);
vi.mock('../directions/useDirections', () => ({ useDirections }));
vi.mock('../auth/AuthProvider', () => ({ useAuth: () => ({ user: { id: 'test-user' } }) }));
vi.mock('../workspaces/WorkspaceProvider', () => ({ useWorkspace: () => ({ enabled: true, activeWorkspace: { workspace_id: 'workspace-1' } }) }));
vi.mock('@tanstack/react-query', () => ({ useQuery: ({ queryKey }: { queryKey: unknown[] }) => { queryKeys.push(queryKey); return queryResults.current ?? { data: undefined, isLoading: true, isError: false }; } }));

describe('AnalyticsWorkspace', () => {
  beforeEach(() => { useDirections.mockReset(); queryResults.current = null; queryKeys.length = 0; });

  it('renders direction-scoped KPIs and currency-separated summaries', () => {
    useDirections.mockReturnValue({
      data: [{ id: 'dir-1', code: 'DIR-01', name: 'Marketing' }, { id: 'dir-2', code: 'DIR-02', name: 'Automation' }],
      isLoading: false,
      isError: false
    });
    queryResults.current = {
      data: {
        leads: [{ id: 'l1', status: 'qualified' }, { id: 'l2', status: 'new' }],
        opportunities: [{ id: 'o1', amount: 1000, currency: 'USD', probability: 50 }],
        conversions: [{ id: 'c1', status: 'approved', amount: 100, currency: 'USD' }],
        commissions: [{ id: 'm1', status: 'paid', amount: 25, currency: 'USD' }]
      },
      isLoading: false,
      isError: false
    };
    render(<AnalyticsWorkspace />);
    expect(queryKeys).toContainEqual(['direction-analytics', 'test-user', 'dir-1', 'workspace-1']);
    expect(screen.getByText('2')).toBeInTheDocument();
    expect(screen.getByText('1 квалифицировано / в работе')).toBeInTheDocument();
    expect(screen.getByText('Взвешенная воронка')).toBeInTheDocument();
    expect(screen.getByText(/500\s?USD/)).toBeInTheDocument();
    expect(screen.getByText(/25\s?USD/)).toBeInTheDocument();
    const select = screen.getByLabelText('Направление');
    fireEvent.change(select, { target: { value: 'dir-2' } });
    expect(select).toHaveValue('dir-2');
  });

  it('shows a loading state', () => {
    useDirections.mockReturnValue({ data: [{ id: 'dir-1', code: 'DIR-01', name: 'Marketing' }], isLoading: false, isError: false });
    queryResults.current = { data: undefined, isLoading: true, isError: false };
    render(<AnalyticsWorkspace />);
    expect(screen.getByRole('status')).toHaveTextContent('Собираем показатели');
  });
});
