type ErrorLike = {
  code?: unknown;
  message?: unknown;
  name?: unknown;
};

/**
 * Convert backend/client failures into bounded user-facing copy.
 * Raw provider messages may contain schema, policy, or infrastructure details;
 * keep them in controlled diagnostics rather than rendering them in the UI.
 */
export function safeErrorMessage(error: unknown, fallback: string): string {
  if (!error || typeof error !== 'object') return fallback;

  const candidate = error as ErrorLike;
  const code = typeof candidate.code === 'string' ? candidate.code : '';
  const message = typeof candidate.message === 'string' ? candidate.message.toLowerCase() : '';
  const name = typeof candidate.name === 'string' ? candidate.name : '';

  if (code === '42501' || /permission denied|not authorized|row-level security/.test(message)) {
    return 'Недостаточно прав для выполнения операции. Проверьте доступ и повторите попытку.';
  }
  if (code === '23505') {
    return 'Такая запись уже существует. Проверьте данные и повторите попытку.';
  }
  if (code === '23503') {
    return 'Связанная запись недоступна. Обновите данные и повторите попытку.';
  }
  if (code === '23514' || code === '22P02') {
    return 'Проверьте заполненные поля и формат данных.';
  }
  if (name === 'AbortError' || code === '57014') {
    return 'Операция была прервана. Повторите попытку.';
  }
  if (/failed to fetch|network request failed|networkerror/.test(message)) {
    return 'Нет соединения с сервером. Проверьте интернет и повторите попытку.';
  }

  return fallback;
}
