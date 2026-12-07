import { fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import MonetizationWorkspace from './MonetizationWorkspace';

const useDirections = vi.hoisted(() => vi.fn());
const queryKeys = vi.hoisted(() => [] as unknown[][]);
vi.mock('../directions/useDirections', () => ({ useDirections }));
vi.mock('../auth/AuthProvider', () => ({ useAuth: () => ({ user: { id: 'test-user' } }) }));
vi.mock('../../integrations/supabase/client', () => ({ getSupabaseClient: () => ({}) }));
vi.mock('../workspaces/WorkspaceProvider', () => ({ useWorkspace: () => ({ enabled: true, tenantDataReady: true, activeWorkspace: { workspace_id: 'workspace-1', workspace_name: 'Workspace One' } }) }));
vi.mock('@tanstack/react-query', () => ({
  useQuery: ({ queryKey }: { queryKey: unknown[] }) => {
    queryKeys.push(queryKey);
    return {
    data: queryKey[0] === 'affiliate-performance'
      ? { clicks: [], conversions: [], commissions: [], links: [] }
      : [],
    isLoading: false, isError: false, dataUpdatedAt: 0
    };
  },
  useMutation: () => ({ mutate: vi.fn(), isPending: false }),
  useQueryClient: () => ({ invalidateQueries: vi.fn() })
}));

describe('MonetizationWorkspace', () => {
  beforeEach(() => { useDirections.mockReset(); queryKeys.length = 0; });
  it('uses workspace enrollment and keeps legacy affiliate tables out of the active UI', () => {
    useDirections.mockReturnValue({
      data: [{ id: 'dir-1', code: 'DIR-01', name: 'Marketing' }, { id: 'dir-2', code: 'DIR-02', name: 'Automation' }],
      isLoading: false, isError: false
    });
    render(<MonetizationWorkspace />);
    expect(queryKeys).toContainEqual(['affiliate_commissions', 'test-user', 'dir-1', 'workspace-1']);
    expect(queryKeys).toContainEqual(['affiliate_payouts', 'test-user', 'dir-1', 'workspace-1']);
    const select = screen.getByLabelText('Направление');
    expect(select).toHaveValue('dir-1');
    expect(screen.getByRole('heading', { name: 'Партнёрская монетизация' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Проверенный каталог' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Подключения рабочего пространства' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Кампании' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Tracking links' })).toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: 'Партнёрские заявки' })).not.toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: 'Affiliate-контент' })).not.toBeInTheDocument();
    expect(queryKeys.some((key) => key.includes('affiliate_offers') || key.includes('affiliate_applications'))).toBe(false);
    expect(screen.getByRole('heading', { name: 'Аналитика эффективности' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Комиссии' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Выплаты' })).toBeInTheDocument();
    expect(screen.getByText('Событий клика пока нет.')).toBeInTheDocument();
    fireEvent.change(select, { target: { value: 'dir-2' } });
    expect(select).toHaveValue('dir-2');
  });
});
