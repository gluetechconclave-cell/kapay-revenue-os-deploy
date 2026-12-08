import { describe, expect, it } from 'vitest';
import { safeErrorMessage } from './safeErrorMessage';

const fallback = 'Не удалось выполнить операцию.';

describe('safeErrorMessage', () => {
  it('maps permission errors without exposing provider details', () => {
    expect(safeErrorMessage({ code: '42501', message: 'permission denied for table private_records' }, fallback))
      .toBe('Недостаточно прав для выполнения операции. Проверьте доступ и повторите попытку.');
  });

  it('maps duplicate and invalid-data errors to actionable copy', () => {
    expect(safeErrorMessage({ code: '23505' }, fallback)).toContain('уже существует');
    expect(safeErrorMessage({ code: '23514' }, fallback)).toContain('формат данных');
  });

  it('maps connectivity and cancellation errors', () => {
    expect(safeErrorMessage(new TypeError('Failed to fetch'), fallback)).toContain('Нет соединения');
    expect(safeErrorMessage({ name: 'AbortError' }, fallback)).toContain('прервана');
  });

  it('uses the supplied safe fallback for unknown errors', () => {
    expect(safeErrorMessage({ message: 'internal host, SQL and policy details' }, fallback)).toBe(fallback);
    expect(safeErrorMessage('raw provider failure', fallback)).toBe(fallback);
  });
});
