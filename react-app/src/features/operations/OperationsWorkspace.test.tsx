import { fireEvent, render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import OperationsWorkspace from './OperationsWorkspace';

const useDirections = vi.hoisted(() => vi.fn());
vi.mock('../directions/useDirections', () => ({ useDirections }));
vi.mock('../tasks/TasksPanel', () => ({
  default: ({ directionId }: { directionId: string }) => <div data-testid="tasks-direction">{directionId}</div>
}));
vi.mock('../activities/ActivitiesPanel', () => ({
  default: ({ directionId }: { directionId: string }) => <div data-testid="activities-direction">{directionId}</div>
}));
vi.mock('../delivery-projects/DeliveryProjectsPanel', () => ({
  default: ({ directionId }: { directionId: string }) => <div data-testid="projects-direction">{directionId}</div>
}));

describe('OperationsWorkspace', () => {
  beforeEach(() => useDirections.mockReset());

  it('shares one direction across tasks and delivery projects', () => {
    useDirections.mockReturnValue({
      data: [{ id: 'dir-1', code: 'DIR-01', name: 'Marketing' }, { id: 'dir-2', code: 'DIR-02', name: 'Automation' }],
      isLoading: false,
      isError: false
    });
    render(<OperationsWorkspace />);
    const select = screen.getByLabelText('Направление');
    expect(screen.getByTestId('tasks-direction')).toHaveTextContent('dir-1');
    expect(screen.getByTestId('projects-direction')).toHaveTextContent('dir-1');
    expect(screen.getByTestId('activities-direction')).toHaveTextContent('dir-1');
    fireEvent.change(select, { target: { value: 'dir-2' } });
    expect(screen.getByTestId('tasks-direction')).toHaveTextContent('dir-2');
    expect(screen.getByTestId('projects-direction')).toHaveTextContent('dir-2');
    expect(screen.getByTestId('activities-direction')).toHaveTextContent('dir-2');
  });
});
