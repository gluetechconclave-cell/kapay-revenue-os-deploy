import { render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import TasksPanel from './TasksPanel';

const useTasks = vi.hoisted(() => vi.fn());
const useAccounts = vi.hoisted(() => vi.fn());\nconst useSaveTask = vi.hoisted(() => vi.fn());\nconst useOpportunities = vi.hoisted(() => vi.fn());
vi.mock('./useTasks', () => ({ useTasks, useSaveTask }));
vi.mock('../accounts/useAccounts', () => ({ useAccounts }));\nvi.mock('../opportunities/useOpportunities', () => ({ useOpportunities }));

describe('TasksPanel', () => {
  beforeEach(() => { useTasks.mockReset(); useAccounts.mockReset(); useSaveTask.mockReset(); useOpportunities.mockReset(); useSaveTask.mockReturnValue({ mutateAsync: vi.fn(), isPending: false }); useOpportunities.mockReturnValue({ data: [] }); });

  it('renders task details and status', () => {
    useTasks.mockReturnValue({
      data: [{ id: 'task-1', title: 'Prepare proposal', status: 'in_progress', priority: 'high', due_at: '2026-12-20T00:00:00Z', account_id: 'account-1' }],
      isLoading: false,
      isError: false
    });
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company' }] });
    render(<TasksPanel directionId="dir-1" />);
    expect(useTasks).toHaveBeenCalledWith('dir-1');
    expect(screen.getByText('Prepare proposal')).toBeInTheDocument();
    expect(screen.getByText('Example Company')).toBeInTheDocument();
    expect(screen.getByText('Высокий')).toBeInTheDocument();
    expect(screen.getByText('В работе')).toBeInTheDocument();
  });

  it('shows safe empty state', () => {
    useTasks.mockReturnValue({ data: [], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [] });
    render(<TasksPanel directionId="dir-1" />);
    expect(screen.getByText('Нет доступных задач для выбранного направления.')).toBeInTheDocument();
  });
});
