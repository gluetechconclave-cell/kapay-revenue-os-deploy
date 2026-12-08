import { render, screen } from '@testing-library/react';

const workspaceState = vi.hoisted(() => ({ enabled: false, can: vi.fn((permission: string) => permission === '__none__') }));
vi.mock('../workspaces/WorkspaceProvider', () => ({ useWorkspace: () => workspaceState }));
import { beforeEach, describe, expect, it, vi } from 'vitest';
import TasksPanel from './TasksPanel';

const useTasks = vi.hoisted(() => vi.fn());
const useAccounts = vi.hoisted(() => vi.fn());
const useSaveTask = vi.hoisted(() => vi.fn());
const useOpportunities = vi.hoisted(() => vi.fn());
vi.mock('./useTasks', () => ({ useTasks, useSaveTask }));
vi.mock('../accounts/useAccounts', () => ({ useAccounts }));
vi.mock('../opportunities/useOpportunities', () => ({ useOpportunities }));

describe('TasksPanel', () => {
  beforeEach(() => { workspaceState.enabled = false; workspaceState.can.mockReset(); workspaceState.can.mockReturnValue(false); useTasks.mockReset(); useAccounts.mockReset(); useSaveTask.mockReset(); useOpportunities.mockReset(); useSaveTask.mockReturnValue({ mutateAsync: vi.fn(), isPending: false }); useOpportunities.mockReturnValue({ data: [] }); });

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
  it('hides task mutation controls from workspace analysts', () => {
    workspaceState.enabled = true;
    workspaceState.can.mockReturnValue(false);
    useTasks.mockReturnValue({ data: [{ id: 'task-1', title: 'Read-only task', status: 'todo', priority: 'normal', due_at: null, account_id: null, opportunity_id: null, assigned_to: 'user-a' }], isLoading: false, isError: false });
    useAccounts.mockReturnValue({ data: [] });
    render(<TasksPanel directionId="dir-1" />);
    expect(screen.queryByRole('button', { name: 'Добавить задачу' })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Изменить' })).not.toBeInTheDocument();
  });
});
