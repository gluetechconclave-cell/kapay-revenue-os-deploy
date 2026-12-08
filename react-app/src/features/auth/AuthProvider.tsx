import {
  createContext,
  useContext,
  useEffect,
  useMemo,
  useState,
  type PropsWithChildren
} from 'react';
import type { AuthError, Session, User } from '@supabase/supabase-js';
import { useQueryClient } from '@tanstack/react-query';
import { getSupabaseClient, isSupabaseConfigured } from '../../integrations/supabase/client';

type AuthContextValue = {
  configured: boolean;
  loading: boolean;
  session: Session | null;
  user: User | null;
  signIn: (email: string, password: string) => Promise<AuthError | null>;
  signUp: (email: string, password: string) => Promise<{ error: AuthError | null; confirmationRequired: boolean }>;
  signOut: () => Promise<AuthError | null>;
};

const AuthContext = createContext<AuthContextValue | null>(null);

export function AuthProvider({ children }: PropsWithChildren) {
  const configured = isSupabaseConfigured();
  const queryClient = useQueryClient();
  const [loading, setLoading] = useState(configured);
  const [session, setSession] = useState<Session | null>(null);

  useEffect(() => {
    if (!configured) return;

    let active = true;
    let authEventReceived = false;
    const supabase = getSupabaseClient();
    const { data: { subscription } } = supabase.auth.onAuthStateChange((_event, nextSession) => {
      if (!active) return;
      authEventReceived = true;
      setSession(nextSession);
      setLoading(false);
    });

    void supabase.auth.getSession().then(({ data, error }) => {
      if (!active) return;
      // Auth events can arrive before the initial getSession() promise resolves.
      // Never let that older snapshot overwrite a newer SIGNED_IN/SIGNED_OUT event.
      if (!authEventReceived && !error) setSession(data.session);
      setLoading(false);
    });

    return () => {
      active = false;
      subscription.unsubscribe();
    };
  }, [configured]);

  // A cache entry created under one identity must never survive an account switch.
  // Keying individual queries by user ID is useful defense-in-depth, not a substitute
  // for clearing legacy or future queries that may not yet carry a complete scope.
  useEffect(() => {
    queryClient.clear();
  }, [session?.user.id, queryClient]);

  const value = useMemo<AuthContextValue>(() => ({
    configured,
    loading,
    session,
    user: session?.user ?? null,
    signIn: async (email, password) => {
      const { error } = await getSupabaseClient().auth.signInWithPassword({ email, password });
      return error;
    },
    signUp: async (email, password) => {
      const { data, error } = await getSupabaseClient().auth.signUp({ email, password });
      return { error, confirmationRequired: !error && !data.session };
    },
    signOut: async () => {
      const { error } = await getSupabaseClient().auth.signOut();
      return error;
    }
  }), [configured, loading, session]);

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth(): AuthContextValue {
  const context = useContext(AuthContext);
  if (!context) throw new Error('useAuth must be used inside AuthProvider');
  return context;
}
