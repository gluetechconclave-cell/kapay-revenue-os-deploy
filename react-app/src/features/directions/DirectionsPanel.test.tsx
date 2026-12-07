import { render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import DirectionsPanel from './DirectionsPanel';

const useDirections = vi.hoisted(() => vi.fn());

vi.mock('./useDirections', () => ({
  useDirections: useDirections
}));

describe('DirectionsPanel', () => {
  beforeEach(() => {
    useDirections.mockReset();
  });

  it('renders active directions returned by the data hook', () => {
    useDirections.mockReturnValue({
      data: [
        { id: '1', code: 'DIR-01', name: 'Marketing', description: null },
        { id: '2', code: 'DIR-02', name: 'Automation', description: null }
      ],
      isLoading: false,
      isError: false
    });

    render(<DirectionsPanel />);

    expect(screen.getByRole('heading', { name: 'Активные направления' })).toBeInTheDocument();
    expect(screen.getByText('DIR-01')).toBeInTheDocument();
    expect(screen.getByText('Marketing')).toBeInTheDocument();
    expect(screen.getByText('DIR-02')).toBeInTheDocument();
    expect(screen.getByText('Automation')).toBeInTheDocument();
  });

  it('shows a loading state while directions are being fetched', () => {
    useDirections.mockReturnValue({ data: undefined, isLoading: true, isError: false });
    render(<DirectionsPanel />);
    expect(screen.getByRole('status')).toHaveTextContent('Загружаем направления из Supabase');
  });

  it('shows a safe error message without exposing backend details', () => {
    useDirections.mockReturnValue({ data: undefined, isLoading: false, isError: true });
    render(<DirectionsPanel />);
    expect(screen.getByRole('alert')).toHaveTextContent('Не удалось загрузить направления');
  });
});
