import { useState, type FormEvent, type PropsWithChildren } from 'react';
import { useAuth } from './AuthProvider';
import LegalDisclaimer from '../../LegalDisclaimer';

export default function AuthGate({ children }: PropsWithChildren) {
  const { configured, loading, user, signIn, signUp, signOut } = useAuth();
  const signupEnabled = import.meta.env.VITE_ENABLE_SIGNUP === 'true';
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');

  if (!configured) {
    return (
      <main className="auth-page">
        <section className="auth-card">
          <p className="eyebrow">Cloud Preview</p>
          <h1>Supabase ещё не подключён</h1>
          <p>Для входа в React Preview нужно задать VITE_SUPABASE_URL и VITE_SUPABASE_PUBLISHABLE_KEY в переменных Preview-среды Cloudflare.</p>
          <p className="auth-note">Секретный service_role key здесь не используется и не должен передаваться браузеру.</p>
        </section>
      </main>
    );
  }

  if (loading) {
    return <main className="auth-page"><p role="status">Проверяем сессию Supabase…</p></main>;
  }

  if (user) {
    return (
      <div className="authenticated-shell">
        <div className="auth-session-bar">
          <span>Вход выполнен: {user.email ?? 'пользователь'}</span>
          <button className="secondary-button" onClick={() => void signOut()}>Выйти</button>
        </div>
        {children}
      </div>
    );
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setMessage('');
    try {
      const error = await signIn(email.trim(), password);
      setMessage(error ? error.message : 'Вход выполнен.');
    } catch {
      setMessage('Не удалось связаться с Supabase. Проверьте настройки Preview-среды.');
    } finally {
      setBusy(false);
    }
  }

  async function createAccount() {
    if (password.length < 8) {
      setMessage('Пароль должен содержать не менее 8 символов.');
      return;
    }
    setBusy(true);
    setMessage('');
    try {
      const result = await signUp(email.trim(), password);
      if (result.error) setMessage(result.error.message);
      else setMessage(result.confirmationRequired
        ? 'Регистрация создана. Проверьте почту для подтверждения адреса.'
        : 'Регистрация завершена. Теперь можно войти.');
    } catch {
      setMessage('Не удалось связаться с Supabase. Проверьте настройки Preview-среды.');
    } finally {
      setBusy(false);
    }
  }

  return (
    <main className="auth-page">
      <section className="auth-card">
        <p className="eyebrow">KAPAY Revenue OS</p>
        <h1>Вход в систему</h1>
        <p>Используйте существующую учётную запись Supabase.</p>
        <form onSubmit={(event) => void submit(event)}>
          <label htmlFor="auth-email">Электронная почта</label>
          <input id="auth-email" type="email" autoComplete="email" required value={email} onChange={(event) => setEmail(event.target.value)} />
          <label htmlFor="auth-password">Пароль</label>
          <input id="auth-password" type="password" autoComplete="current-password" minLength={8} required value={password} onChange={(event) => setPassword(event.target.value)} />
          <button type="submit" disabled={busy}>{busy ? 'Подождите…' : 'Войти'}</button>
          {signupEnabled && <button type="button" className="secondary-button" disabled={busy} onClick={() => void createAccount()}>Создать аккаунт</button>}
        </form>
        {message && <p className="auth-message" role="status">{message}</p>}
        <LegalDisclaimer placement="registration" />
        <p className="auth-note">{signupEnabled
          ? 'После регистрации администратор назначает роль и доступные направления. Права доступа по-прежнему контролируются Supabase RLS.'
          : 'Самостоятельная регистрация временно отключена до завершения workspace-изоляции и проверки политик доступа. Используйте существующую учётную запись.'}</p>
      </section>
    </main>
  );
}
