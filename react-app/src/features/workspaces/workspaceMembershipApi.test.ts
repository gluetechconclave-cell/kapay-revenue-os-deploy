import { describe, expect, it } from 'vitest';
import { isValidInvitationEmail, readInvitationToken } from './workspaceMembershipApi';

describe('workspace membership client validation', () => {
  it('normalizes email validation without accepting malformed addresses', () => {
    expect(isValidInvitationEmail('  teammate@example.com  ')).toBe(true);
    expect(isValidInvitationEmail('not-an-email')).toBe(false);
    expect(isValidInvitationEmail('a@b')).toBe(false);
    expect(isValidInvitationEmail('')).toBe(false);
    expect(isValidInvitationEmail('x'.repeat(321) + '@example.com')).toBe(false);
  });

  it('accepts only bounded invitation tokens and reads them from the URL query', () => {
    const token = 'a'.repeat(43);
    expect(readInvitationToken(`?token=${token}`)).toBe(token);
    expect(readInvitationToken('?token=short')).toBeNull();
    expect(readInvitationToken('')).toBeNull();
    expect(readInvitationToken(`?token=${'a'.repeat(513)}`)).toBeNull();
  });
});
