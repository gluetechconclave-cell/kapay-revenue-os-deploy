import { fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import MonetizationWorkspace from './MonetizationWorkspace';

const useDirections = vi.hoisted(() => vi.fn());
vi.mock('../directions/useDirections', () => ({ useDirections }));
vi.mock('../auth/AuthProvider', () => ({ useAuth: () => ({ user: { id: 'test-user' } }) }));
vi.mock('@tanstack/react-query', () => ({
  useQuery: ({ queryKey }: { queryKey: unknown[] }) => ({
    data: queryKey[0] === 'affiliate-performance'
      ? { clicks: [], conversions: [], commissions: [], links: [] }
      : [],
    isLoading: false, isError: false, dataUpdatedAt: 0
  }),
  useMutation: () => ({ mutate: vi.fn(), isPending: false }),
  useQueryClient: () => ({ invalidateQueries: vi.fn() })
}));

describe('MonetizationWorkspace', () => {
  beforeEach(() => useDirections.mockReset());
  it('shares one direction across affiliate workflows, analytics, commissions and payouts', () => {
    useDirections.mockReturnValue({
      data: [{ id: 'dir-1', code: 'DIR-01', name: 'Marketing' }, { id: 'dir-2', code: 'DIR-02', name: 'Automation' }],
      isLoading: false, isError: false
    });
    render(<MonetizationWorkspace />);
    const select = screen.getByLabelText('Направление');
    expect(select).toHaveValue('dir-1');
    expect(screen.getByRole('heading', { name: 'Рекламодатели' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Управление офферами' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Новый рекламодатель' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Новый оффер' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Рекламные кампании' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Новая кампания' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Tracking-ссылки' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Партнёрские заявки' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Новая партнёрская заявка' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Affiliate-контент' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Новый affiliate-материал' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Новая tracking-ссылка' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Аналитика эффективности' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Комиссии' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Выплаты' })).toBeInTheDocument();
    expect(screen.getByText('Событий клика пока нет.')).toBeInTheDocument();
    fireEvent.change(select, { target: { value: 'dir-2' } });
    expect(select).toHaveValue('dir-2');
  });
});
