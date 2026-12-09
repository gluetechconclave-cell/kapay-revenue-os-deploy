import { cleanup, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AuthProvider, useAuth } from './AuthProvider';

const authMocks = vi.hoisted(() => ({
  getSession: vi.fn(),
  onAuthStateChange: vi.fn(),
  unsubscribe: vi.fn()
}));

vi.mock('../../integrations/supabase/client', () => ({
  isSupabaseConfigured: () => true,
  getSupabaseClient: () => ({
    auth: {
      getSession: authMocks.getSession,
      onAuthStateChange: authMocks.onAuthStateChange
    }
  })
}));

function AuthProbe() {
  const { loading, user } = useAuth();
  return <p>{loading ? 'loading' : user ? 'authenticated' : 'anonymous'}</p>;
}

describe('AuthProvider session bootstrap', () => {
  beforeEach(() => {
    authMocks.getSession.mockReset();
    authMocks.onAuthStateChange.mockReset();
    authMocks.unsubscribe.mockReset();
    authMocks.onAuthStateChange.mockReturnValue({
      data: { subscription: { unsubscribe: authMocks.unsubscribe } }
    });
  });

  afterEach(() => {
    cleanup();
  });

  it('releases the loading gate when getSession rejects', async () => {
    authMocks.getSession.mockRejectedValue(new Error('temporary network failure'));

    render(
      <AuthProvider>
        <AuthProbe />
      </AuthProvider>
    );

    expect(screen.getByText('loading')).toBeInTheDocument();
    await waitFor(() => expect(screen.getByText('anonymous')).toBeInTheDocument());
  });

  it('unsubscribes from auth state changes when unmounted', () => {
    authMocks.getSession.mockReturnValue(new Promise(() => undefined));

    const { unmount } = render(
      <AuthProvider>
        <AuthProbe />
      </AuthProvider>
    );

    unmount();
    expect(authMocks.unsubscribe).toHaveBeenCalledOnce();
  });
});
