import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import AuthGate from './AuthGate';

const authState = vi.hoisted(() => ({
  configured: true,
  loading: false,
  user: null as null,
  signIn: vi.fn().mockResolvedValue(null),
  signUp: vi.fn().mockResolvedValue({ error: null, confirmationRequired: false }),
  signOut: vi.fn().mockResolvedValue(null)
}));

vi.mock('./AuthProvider', () => ({
  useAuth: () => authState
}));

describe('AuthGate signup safety', () => {
  beforeEach(() => {
    vi.stubEnv('VITE_ENABLE_SIGNUP', 'false');
    authState.configured = true;
    authState.loading = false;
    authState.user = null;
    authState.signIn.mockClear();
    authState.signUp.mockClear();
    authState.signOut.mockClear();
  });

  afterEach(() => {
    cleanup();
    vi.unstubAllEnvs();
  });

  it('keeps self-service registration hidden by default', () => {
    render(<AuthGate><div>Protected app</div></AuthGate>);

    expect(screen.getByRole('button', { name: 'Войти' })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Создать аккаунт' })).not.toBeInTheDocument();
    expect(screen.getByText(/регистрация временно отключена/i)).toBeInTheDocument();
  });

  it('shows registration only when the explicit environment flag is enabled', () => {
    vi.stubEnv('VITE_ENABLE_SIGNUP', 'true');
    render(<AuthGate><div>Protected app</div></AuthGate>);

    expect(screen.getByRole('button', { name: 'Создать аккаунт' })).toBeInTheDocument();
  });
});
