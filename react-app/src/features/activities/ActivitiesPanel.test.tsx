import { render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import ActivitiesPanel from './ActivitiesPanel';

const useActivities = vi.hoisted(() => vi.fn());
const useAccounts = vi.hoisted(() => vi.fn());\nconst useSaveActivity = vi.hoisted(() => vi.fn());\nconst useContacts = vi.hoisted(() => vi.fn());\nconst useOpportunities = vi.hoisted(() => vi.fn());
vi.mock('./useActivities', () => ({ useActivities, useSaveActivity }));
vi.mock('../accounts/useAccounts', () => ({ useAccounts }));\nvi.mock('../contacts/useContacts', () => ({ useContacts }));\nvi.mock('../opportunities/useOpportunities', () => ({ useOpportunities }));

describe('ActivitiesPanel', () => {
  beforeEach(() => { useActivities.mockReset(); useAccounts.mockReset(); useSaveActivity.mockReset(); useContacts.mockReset(); useOpportunities.mockReset(); useSaveActivity.mockReturnValue({ mutateAsync: vi.fn(), isPending: false }); useContacts.mockReturnValue({ data: [] }); useOpportunities.mockReturnValue({ data: [] }); });
  it('renders activity timeline with account association', () => {
    useActivities.mockReturnValue({
      data: [{ id: 'activity-1', activity_type: 'meeting', subject: 'Kick-off meeting', details: 'Initial scope review', occurred_at: '2026-12-06T10:00:00Z', account_id: 'account-1' }],
      isLoading: false,
      isError: false
    });
    useAccounts.mockReturnValue({ data: [{ id: 'account-1', name: 'Example Company' }] });
    render(<ActivitiesPanel directionId="dir-1" />);
    expect(useActivities).toHaveBeenCalledWith('dir-1');
    expect(screen.getByRole('heading', { name: 'История активности' })).toBeInTheDocument();
    expect(screen.getByText('Kick-off meeting')).toBeInTheDocument();
    expect(screen.getByText('Initial scope review')).toBeInTheDocument();
    expect(screen.getByText('Встреча')).toBeInTheDocument();
    expect(screen.getByText('Example Company')).toBeInTheDocument();
  });
});
