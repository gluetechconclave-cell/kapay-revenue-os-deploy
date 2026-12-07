import { fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import SalesWorkspace from './SalesWorkspace';

const useDirections = vi.hoisted(() => vi.fn());
vi.mock('../directions/useDirections', () => ({ useDirections }));
vi.mock('../leads/LeadsPanel', () => ({
  default: ({ directionId }: { directionId: string }) => <div data-testid="leads-direction">{directionId}</div>
}));
vi.mock('../opportunities/OpportunitiesPanel', () => ({
  default: ({ directionId }: { directionId: string }) => <div data-testid="opportunities-direction">{directionId}</div>
}));

describe('SalesWorkspace', () => {
  beforeEach(() => useDirections.mockReset());

  it('shares one selected direction across leads and opportunities', () => {
    useDirections.mockReturnValue({
      data: [{ id: 'dir-1', code: 'DIR-01', name: 'Marketing' }, { id: 'dir-2', code: 'DIR-02', name: 'Automation' }],
      isLoading: false,
      isError: false
    });
    render(<SalesWorkspace />);
    const select = screen.getByLabelText('Направление');
    expect(select).toHaveValue('dir-1');
    expect(screen.getByTestId('leads-direction')).toHaveTextContent('dir-1');
    expect(screen.getByTestId('opportunities-direction')).toHaveTextContent('dir-1');
    fireEvent.change(select, { target: { value: 'dir-2' } });
    expect(screen.getByTestId('leads-direction')).toHaveTextContent('dir-2');
    expect(screen.getByTestId('opportunities-direction')).toHaveTextContent('dir-2');
  });
});
