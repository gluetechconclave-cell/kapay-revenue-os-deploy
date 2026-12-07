# Account-owned demonstration workspace

## Product behavior

Every newly registered Supabase user receives a private KAPAY demonstration workspace through an AFTER INSERT trigger on auth.users. The seed is idempotent and contains 85 synthetic records: five in each of 17 categories.

The workspace remains in the dedicated **Тестовые данные** category. It is not mixed into operational CRM, sales, delivery, affiliate, analytics or finance tables.

## Connected sample journey

The sample record graph demonstrates:

1. CRM company and contact.
2. Lead and sales opportunity.
3. Project, task and activity.
4. Advertiser and offer.
5. Campaign and tracking link.
6. Synthetic click and conversion events.
7. Illustrative commission and non-payable payout forecast.
8. A model-only economics summary.

The linked records use stable workspace-local keys such as accounts-01, leads-01, campaigns-01, clicks-01 and commissions-01. Relationships are displayed alongside each row.

## Illustrative economics

The scenario displays 100 synthetic clicks, 12 synthetic conversions, 18,000 RUB modeled conversion value, 4,500 RUB modeled commission, 1,500 RUB hypothetical traffic cost and 3,000 RUB modeled net potential. These are fixed educational assumptions, not live events, actual earnings, financial ledger entries, payable balances or a guarantee of results.

## Isolation and lifecycle

- demo_workspaces.owner_id ties each workspace to exactly one Supabase Auth user.
- demo_records.workspace_id isolates all sample records within that workspace.
- RLS restricts reads and deletes to the authenticated owner.
- No anonymous access, no service-role credential in the browser and no writes to operational business/finance tables.
- Deleting the workspace cascades only to its own demo records.
- restore_demo_workspace() recreates the sample for the current authenticated user.
- The frontend labels the sample as synthetic and exposes delete/restore controls.
- Demo records are not used by operational analytics because they live in dedicated tables.

## Deployment boundary

The migration is committed to the isolated feature/account-demo-seed branch for review. It has **not** been applied to the existing Supabase project. Automatic seeding will only become active after the migration is reviewed and explicitly applied to the target database. Production deployment, the existing main branch, live RLS policies and existing financial records remain untouched.

## Verification still required

- Apply migration only in a dedicated non-production Supabase environment first.
- Register a disposable test account and confirm 85 rows / 17 categories are seeded once.
- Confirm a second account cannot read, update or delete the first account's workspace.
- Confirm deleting and restoring affects only the current account.
- Confirm operational tables and affiliate analytics remain unchanged.
- Run the repository's CI and browser checks against the Preview app.
