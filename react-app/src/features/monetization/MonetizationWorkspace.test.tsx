import { fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import MonetizationWorkspace from './MonetizationWorkspace';

const useDirections = vi.hoisted(() => vi.fn());
vi.mock('../directions/useDirections', () => ({ useDirections }));
vi.mock('../auth/AuthProvider', () => ({ useAuth: () => ({ user: { id: 'test-user' } }) }));
vi.mock('@tanstack/react-query', () => ({ useQuery: () => ({ data: [], isLoading: false, isError: false }) }));

describe('MonetizationWorkspace', () => {
  beforeEach(() => useDirections.mockReset());
  it('shares one direction across affiliate offers, campaigns, commissions and payouts', () => {
    useDirections.mockReturnValue({
      data: [{ id: 'dir-1', code: 'DIR-01', name: 'Marketing' }, { id: 'dir-2', code: 'DIR-02', name: 'Automation' }],
      isLoading: false, isError: false
    });
    render(<MonetizationWorkspace />);
    const select = screen.getByLabelText('Направление');
    expect(select).toHaveValue('dir-1');
    expect(screen.getByRole('heading', { name: 'Партнёрские офферы' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Рекламные кампании' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Комиссии' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Выплаты' })).toBeInTheDocument();
    fireEvent.change(select, { target: { value: 'dir-2' } });
    expect(select).toHaveValue('dir-2');
  });
});
