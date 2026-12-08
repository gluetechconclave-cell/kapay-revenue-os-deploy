import { cleanup, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import { MemoryRouter, useLocation } from 'react-router-dom';
import { WorkspaceInviteTokenProvider, useWorkspaceInviteToken } from './WorkspaceInviteTokenProvider';

function Probe() {
  const { token } = useWorkspaceInviteToken();
  const location = useLocation();
  return <div><span data-testid="token">{token ?? 'none'}</span><span data-testid="search">{location.search}</span></div>;
}

describe('workspace invitation token boundary', () => {
  afterEach(() => cleanup());

  it('keeps the token in memory and removes it from the address bar query', async () => {
    const token = 'x'.repeat(43);
    render(<MemoryRouter initialEntries={[`/workspace-invite?token=${token}&campaign=test`]}>
      <WorkspaceInviteTokenProvider><Probe /></WorkspaceInviteTokenProvider>
    </MemoryRouter>);
    expect(screen.getByTestId('token')).toHaveTextContent(token);
    await waitFor(() => expect(screen.getByTestId('search')).toHaveTextContent('campaign=test'));
    expect(screen.getByTestId('search')).not.toHaveTextContent('token=');
  });

  it('drops malformed tokens while still removing the token parameter', async () => {
    render(<MemoryRouter initialEntries={['/workspace-invite?token=short']}>
      <WorkspaceInviteTokenProvider><Probe /></WorkspaceInviteTokenProvider>
    </MemoryRouter>);
    expect(screen.getByTestId('token')).toHaveTextContent('none');
    await waitFor(() => expect(screen.getByTestId('search')).toBeEmptyDOMElement());
  });
});
