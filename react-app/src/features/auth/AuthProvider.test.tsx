import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { act, cleanup, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AuthProvider, useAuth } from './AuthProvider';

const authState = vi.hoisted(() => ({
  callback: undefined as ((event: string, session: { user: { id: string } } | null) => void) | undefined
}));

vi.mock('../../integrations/supabase/client', () => ({
  isSupabaseConfigured: () => true,
  getSupabaseClient: () => ({
    auth: {
      onAuthStateChange: (callback: (event: string, session: { user: { id: string } } | null) => void) => {
        authState.callback = callback;
        return { data: { subscription: { unsubscribe: vi.fn() } } };
      },
      getSession: async () => ({ data: { session: null }, error: null }),
      signInWithPassword: vi.fn(),
      signUp: vi.fn(),
      signOut: vi.fn()
    }
  })
}));

function AuthProbe() {
  const { user } = useAuth();
  return <p data-testid="auth-user">{user?.id ?? 'signed-out'}</p>;
}

function renderAuthProvider() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } }
  });
  const view = render(
    <QueryClientProvider client={queryClient}>
      <AuthProvider>
        <AuthProbe />
      </AuthProvider>
    </QueryClientProvider>
  );
  return { ...view, queryClient };
}

describe('AuthProvider query-cache isolation', () => {
  beforeEach(() => {
    authState.callback = undefined;
  });

  afterEach(() => {
    cleanup();
  });

  it('clears cached data when a signed-out session becomes authenticated', async () => {
    const { queryClient } = renderAuthProvider();
    queryClient.setQueryData(['legacy-unscoped-accounts'], [{ id: 'private-record' }]);

    act(() => {
      authState.callback?.('SIGNED_IN', { user: { id: 'user-a' } });
    });

    expect(await screen.findByTestId('auth-user')).toHaveTextContent('user-a');
    await waitFor(() => {
      expect(queryClient.getQueryData(['legacy-unscoped-accounts'])).toBeUndefined();
    });
  });

  it('clears cached data when the authenticated account changes', async () => {
    const { queryClient } = renderAuthProvider();

    act(() => {
      authState.callback?.('SIGNED_IN', { user: { id: 'user-a' } });
    });
    expect(await screen.findByTestId('auth-user')).toHaveTextContent('user-a');

    queryClient.setQueryData(['legacy-unscoped-accounts'], [{ id: 'user-a-record' }]);
    act(() => {
      authState.callback?.('SIGNED_IN', { user: { id: 'user-b' } });
    });

    expect(await screen.findByTestId('auth-user')).toHaveTextContent('user-b');
    await waitFor(() => {
      expect(queryClient.getQueryData(['legacy-unscoped-accounts'])).toBeUndefined();
    });
  });

  it('does not clear cached data for a token refresh belonging to the same user', async () => {
    const { queryClient } = renderAuthProvider();

    act(() => {
      authState.callback?.('SIGNED_IN', { user: { id: 'user-a' } });
    });
    expect(await screen.findByTestId('auth-user')).toHaveTextContent('user-a');

    const cached = [{ id: 'still-valid-for-user-a' }];
    queryClient.setQueryData(['legacy-unscoped-accounts'], cached);
    act(() => {
      authState.callback?.('TOKEN_REFRESHED', { user: { id: 'user-a' } });
    });

    expect(queryClient.getQueryData(['legacy-unscoped-accounts'])).toEqual(cached);
  });
});
