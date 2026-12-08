import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { act, renderHook, waitFor } from '@testing-library/react';
import type { ReactNode } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { useAccounts, useSaveAccount } from './accounts/useAccounts';
import { useContacts, useSaveContact } from './contacts/useContacts';

const getSupabaseClient = vi.hoisted(() => vi.fn());
vi.mock('../integrations/supabase/client', () => ({ getSupabaseClient }));
vi.mock('./auth/AuthProvider', () => ({
  useAuth: () => ({ user: { id: 'user-a' } })
}));
vi.mock('./workspaces/WorkspaceProvider', () => ({
  useWorkspace: () => ({
    enabled: false,
    tenantDataReady: false,
    activeWorkspace: null
  })
}));

function createWrapper() {
  const client = new QueryClient({
    defaultOptions: { queries: { retry: false }, mutations: { retry: false } }
  });
  return ({ children }: { children: ReactNode }) => (
    <QueryClientProvider client={client}>{children}</QueryClientProvider>
  );
}

afterEach(() => {
  getSupabaseClient.mockReset();
});

describe('CRM tenant rollout gate', () => {
  it('does not issue an unscoped accounts read in legacy mode', async () => {
    const { result } = renderHook(() => useAccounts(), { wrapper: createWrapper() });

    await waitFor(() => expect(result.current.isError).toBe(true));
    expect(result.current.error?.message).toBe('Доступ к CRM закрыт до завершения изоляции данных.');
    expect(getSupabaseClient).not.toHaveBeenCalled();
  });

  it('rejects account writes before contacting Supabase when tenant scope is unavailable', async () => {
    const { result } = renderHook(() => useSaveAccount(), { wrapper: createWrapper() });

    await act(async () => {
      await expect(result.current.mutateAsync({
        values: { name: 'Blocked account' }
      })).rejects.toThrow('Доступ к CRM закрыт до завершения изоляции данных.');
    });
    expect(getSupabaseClient).not.toHaveBeenCalled();
  });

  it('does not issue an unscoped contacts read in legacy mode', async () => {
    const { result } = renderHook(() => useContacts(), { wrapper: createWrapper() });

    await waitFor(() => expect(result.current.isError).toBe(true));
    expect(result.current.error?.message).toBe('Доступ к CRM закрыт до завершения изоляции данных.');
    expect(getSupabaseClient).not.toHaveBeenCalled();
  });

  it('rejects contact writes before contacting Supabase when tenant scope is unavailable', async () => {
    const { result } = renderHook(() => useSaveContact(), { wrapper: createWrapper() });

    await act(async () => {
      await expect(result.current.mutateAsync({
        values: { full_name: 'Blocked contact', account_id: null }
      })).rejects.toThrow('Доступ к CRM закрыт до завершения изоляции данных.');
    });
    expect(getSupabaseClient).not.toHaveBeenCalled();
  });
});
