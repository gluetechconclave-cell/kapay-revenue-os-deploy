import { fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import MonetizationWorkspace from './MonetizationWorkspace';

const useDirections = vi.hoisted(() => vi.fn());
const queryKeys = vi.hoisted(() => [] as unknown[][]);
vi.mock('../directions/useDirections', () => ({ useDirections }));
vi.mock('../auth/AuthProvider', () => ({ useAuth: () => ({ user: { id: 'test-user' } }) }));
vi.mock('../workspaces/WorkspaceProvider', () => ({ useWorkspace: () => ({ enabled: true, activeWorkspace: { workspace_id: 'workspace-1' } }) }));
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
  it('keeps tenant-ready campaign/content workflows visible and hides unowned legacy and finance data', () => {
    useDirections.mockReturnValue({
      data: [{ id: 'dir-1', code: 'DIR-01', name: 'Marketing' }, { id: 'dir-2', code: 'DIR-02', name: 'Automation' }],
      isLoading: false, isError: false
    });
    render(<MonetizationWorkspace />);
    expect(queryKeys).toContainEqual(['affiliate_commissions', 'test-user', 'dir-1', 'workspace-1']);
    expect(queryKeys).toContainEqual(['affiliate_payouts', 'test-user', 'dir-1', 'workspace-1']);
    const select = screen.getByLabelText('Направление');
    expect(select).toHaveValue('dir-1');
    expect(screen.queryByRole('heading', { name: 'Рекламодатели' })).not.toBeInTheDocument();
    expect(screen.queryByRole('heading', { name: 'Управление офферами' })).not.toBeInTheDocument();
    expect(screen.getByText(/Для рекламодателей и офферов ещё не завершены/)).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Рекламные кампании' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Новая кампания' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Tracking-ссылки' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Партнёрские заявки' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Новая партнёрская заявка' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Affiliate-контент' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Новый affiliate-материал' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Новая tracking-ссылка' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Аналитика эффективности' })).toBeInTheDocument();
    expect(screen.getByText(/Не удалось загрузить аналитику/)).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Комиссии' })).toBeInTheDocument();
    expect(screen.getByText(/Нет доступа к комиссиям/)).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Выплаты' })).toBeInTheDocument();
    expect(screen.getByText(/Нет доступа к выплатам/)).toBeInTheDocument();
    fireEvent.change(select, { target: { value: 'dir-2' } });
    expect(select).toHaveValue('dir-2');
  });
});
