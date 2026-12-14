import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { createElement, type PropsWithChildren } from 'react';
import { renderHook, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { useAccounts, useSaveAccount } from '../accounts/useAccounts';
import { useContacts, useSaveContact } from '../contacts/useContacts';
import { useLeads, useSaveLead } from '../leads/useLeads';
import { useOpportunities, useSaveOpportunity } from '../opportunities/useOpportunities';
import { useTasks, useSaveTask } from '../tasks/useTasks';
import { useActivities, useSaveActivity } from '../activities/useActivities';
import { useDeliveryProjects, useSaveDeliveryProject } from '../delivery-projects/useDeliveryProjects';

const mocks = vi.hoisted(() => ({
  user: { id: 'user-a' },
  workspace: {
    enabled: true,
    tenantDataReady: true,
    activeWorkspace: { workspace_id: 'workspace-a' }
  },
  calls: [] as Array<{ table: string; operation: string; args: unknown[] }>,
  client: { from: vi.fn() }
}));

vi.mock('../auth/AuthProvider', () => ({ useAuth: () => ({ user: mocks.user }) }));
vi.mock('../workspaces/WorkspaceProvider', () => ({ useWorkspace: () => mocks.workspace }));
vi.mock('../../integrations/supabase/client', () => ({
  getSupabaseClient: () => mocks.client
}));

type QueryBuilder = {
  select: (...args: unknown[]) => QueryBuilder;
  eq: (...args: unknown[]) => QueryBuilder;
  order: (...args: unknown[]) => QueryBuilder;
  abortSignal: (signal: AbortSignal) => Promise<{ data: never[]; error: null }>;
  update: (...args: unknown[]) => QueryBuilder;
  insert: (...args: unknown[]) => QueryBuilder;
  single: () => Promise<{ data: { id: string }; error: null }>;
};

function makeBuilder(table: string): QueryBuilder {
  const builder = {} as QueryBuilder;
  const record = (operation: string, ...args: unknown[]) => {
    mocks.calls.push({ table, operation, args });
    return builder;
  };
  builder.select = (...args) => record('select', ...args);
  builder.eq = (...args) => record('eq', ...args);
  builder.order = (...args) => record('order', ...args);
  builder.abortSignal = async (signal) => {
    record('abortSignal', signal);
    return { data: [], error: null };
  };
  builder.update = (...args) => record('update', ...args);
  builder.insert = (...args) => record('insert', ...args);
  builder.single = async () => ({ data: { id: 'created-row' }, error: null });
  return builder;
}

function createWrapper() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false }, mutations: { retry: false } }
  });
  return ({ children }: PropsWithChildren) =>
    createElement(QueryClientProvider, { client: queryClient }, children);
}

describe('tenant-owned data hooks workspace scope', () => {
  beforeEach(() => {
    // Restore an enabled tenant context for each positive-path contract test.
    // The explicit fail-closed test below disables these flags locally.
    mocks.workspace.enabled = true;
    mocks.workspace.tenantDataReady = true;
    mocks.workspace.activeWorkspace = { workspace_id: 'workspace-a' };
    mocks.calls.length = 0;
    mocks.client.from.mockReset();
    mocks.client.from.mockImplementation((table: string) => makeBuilder(table));
  });

  it('keeps CRM reads idle until workspace tenant data is explicitly enabled', () => {
    mocks.workspace.enabled = false;
    mocks.workspace.tenantDataReady = false;
    const accounts = renderHook(() => useAccounts(), { wrapper: createWrapper() });
    const contacts = renderHook(() => useContacts(), { wrapper: createWrapper() });
    expect(accounts.result.current.fetchStatus).toBe('idle');
    expect(contacts.result.current.fetchStatus).toBe('idle');
    expect(mocks.calls).toEqual([]);
  });
  it('scopes account reads to the active workspace', async () => {
    const { result } = renderHook(() => useAccounts(), { wrapper: createWrapper() });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(mocks.calls).toContainEqual({
      table: 'accounts',
      operation: 'eq',
      args: ['workspace_id', 'workspace-a']
    });
    expect(result.current.data).toEqual([]);
  });

  it('attaches the active workspace to new account records', async () => {
    const { result } = renderHook(() => useSaveAccount(), { wrapper: createWrapper() });
    await result.current.mutateAsync({ values: { name: 'Acme' } as never });
    expect(mocks.calls).toContainEqual({
      table: 'accounts',
      operation: 'insert',
      args: [expect.objectContaining({
        name: 'Acme',
        created_by: 'user-a',
        workspace_id: 'workspace-a'
      })]
    });
  });

  it('scopes contact reads to the active workspace', async () => {
    const { result } = renderHook(() => useContacts(), { wrapper: createWrapper() });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(mocks.calls).toContainEqual({
      table: 'contacts',
      operation: 'eq',
      args: ['workspace_id', 'workspace-a']
    });
  });

  it('attaches the active workspace to new contact records', async () => {
    const { result } = renderHook(() => useSaveContact(), { wrapper: createWrapper() });
    await result.current.mutateAsync({ values: { full_name: 'Alex Example' } as never });
    expect(mocks.calls).toContainEqual({
      table: 'contacts',
      operation: 'insert',
      args: [expect.objectContaining({
        full_name: 'Alex Example',
        created_by: 'user-a',
        workspace_id: 'workspace-a'
      })]
    });
  });

  it('scopes lead reads by direction and active workspace', async () => {
    const { result } = renderHook(() => useLeads('direction-1'), { wrapper: createWrapper() });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(mocks.calls).toContainEqual({
      table: 'leads',
      operation: 'eq',
      args: ['workspace_id', 'workspace-a']
    });
    expect(mocks.calls).toContainEqual({
      table: 'leads',
      operation: 'eq',
      args: ['direction_id', 'direction-1']
    });
  });

  it('attaches the active workspace to new lead records', async () => {
    const { result } = renderHook(() => useSaveLead(), { wrapper: createWrapper() });
    await result.current.mutateAsync({ values: { direction_id: 'direction-1', title: 'Qualified lead' } as never });
    expect(mocks.calls).toContainEqual({
      table: 'leads',
      operation: 'insert',
      args: [expect.objectContaining({
        direction_id: 'direction-1',
        title: 'Qualified lead',
        owner_id: 'user-a',
        workspace_id: 'workspace-a'
      })]
    });
  });

  it('scopes opportunity reads by direction and active workspace', async () => {
    const { result } = renderHook(() => useOpportunities('direction-1'), { wrapper: createWrapper() });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(mocks.calls).toContainEqual({
      table: 'opportunities',
      operation: 'eq',
      args: ['workspace_id', 'workspace-a']
    });
    expect(mocks.calls).toContainEqual({
      table: 'opportunities',
      operation: 'eq',
      args: ['direction_id', 'direction-1']
    });
  });

  it('attaches the active workspace to new opportunity records', async () => {
    const { result } = renderHook(() => useSaveOpportunity(), { wrapper: createWrapper() });
    await result.current.mutateAsync({ values: { direction_id: 'direction-1', title: 'New opportunity' } as never });
    expect(mocks.calls).toContainEqual({
      table: 'opportunities',
      operation: 'insert',
      args: [expect.objectContaining({
        direction_id: 'direction-1',
        title: 'New opportunity',
        owner_id: 'user-a',
        workspace_id: 'workspace-a'
      })]
    });
  });

  it('scopes task reads by direction and active workspace', async () => {
    const { result } = renderHook(() => useTasks('direction-1'), { wrapper: createWrapper() });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(mocks.calls).toContainEqual({ table: 'tasks', operation: 'eq', args: ['workspace_id', 'workspace-a'] });
    expect(mocks.calls).toContainEqual({ table: 'tasks', operation: 'eq', args: ['direction_id', 'direction-1'] });
  });

  it('attaches the active workspace to new task records', async () => {
    const { result } = renderHook(() => useSaveTask(), { wrapper: createWrapper() });
    await result.current.mutateAsync({ values: { direction_id: 'direction-1', title: 'Prepare proposal' } as never });
    expect(mocks.calls).toContainEqual({
      table: 'tasks', operation: 'insert',
      args: [expect.objectContaining({ direction_id: 'direction-1', title: 'Prepare proposal', created_by: 'user-a', workspace_id: 'workspace-a' })]
    });
  });

  it('scopes activity reads by direction and active workspace', async () => {
    const { result } = renderHook(() => useActivities('direction-1'), { wrapper: createWrapper() });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(mocks.calls).toContainEqual({ table: 'activities', operation: 'eq', args: ['workspace_id', 'workspace-a'] });
    expect(mocks.calls).toContainEqual({ table: 'activities', operation: 'eq', args: ['direction_id', 'direction-1'] });
  });

  it('attaches the active workspace to new activity records', async () => {
    const { result } = renderHook(() => useSaveActivity(), { wrapper: createWrapper() });
    await result.current.mutateAsync({ values: { direction_id: 'direction-1', subject: 'Client call' } as never });
    expect(mocks.calls).toContainEqual({
      table: 'activities', operation: 'insert',
      args: [expect.objectContaining({ direction_id: 'direction-1', subject: 'Client call', created_by: 'user-a', workspace_id: 'workspace-a' })]
    });
  });

  it('scopes delivery project reads by direction and active workspace', async () => {
    const { result } = renderHook(() => useDeliveryProjects('direction-1'), { wrapper: createWrapper() });
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
    expect(mocks.calls).toContainEqual({ table: 'delivery_projects', operation: 'eq', args: ['workspace_id', 'workspace-a'] });
    expect(mocks.calls).toContainEqual({ table: 'delivery_projects', operation: 'eq', args: ['direction_id', 'direction-1'] });
  });

  it('attaches the active workspace to new delivery project records', async () => {
    const { result } = renderHook(() => useSaveDeliveryProject(), { wrapper: createWrapper() });
    await result.current.mutateAsync({ values: { direction_id: 'direction-1', name: 'Client onboarding' } as never });
    expect(mocks.calls).toContainEqual({
      table: 'delivery_projects', operation: 'insert',
      args: [expect.objectContaining({ direction_id: 'direction-1', name: 'Client onboarding', owner_id: 'user-a', workspace_id: 'workspace-a' })]
    });
  });
});
