-- Contract test harness only. This creates a disposable minimal model in CI.
-- It is NOT a migration for the live KAPAY Supabase project.
BEGIN;

CREATE ROLE authenticated NOLOGIN;
CREATE ROLE anon NOLOGIN;

CREATE SCHEMA auth;
CREATE SCHEMA private;

CREATE OR REPLACE FUNCTION auth.uid()
RETURNS uuid
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT NULLIF(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;

CREATE TABLE public.workspaces (
  id uuid PRIMARY KEY,
  name text NOT NULL
);

CREATE TABLE private.workspace_memberships (
  workspace_id uuid NOT NULL REFERENCES public.workspaces(id) ON DELETE CASCADE,
  user_id uuid NOT NULL,
  role text NOT NULL CHECK (role IN ('owner','admin','manager','operator','analyst','finance_viewer')),
  status text NOT NULL CHECK (status IN ('invited','active','suspended')),
  PRIMARY KEY (workspace_id, user_id)
);

ALTER TABLE private.workspace_memberships ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.workspace_memberships FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO authenticated;

CREATE OR REPLACE FUNCTION private.is_workspace_member(p_workspace_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM private.workspace_memberships AS wm
    WHERE wm.workspace_id = p_workspace_id
      AND wm.user_id = (SELECT auth.uid())
      AND wm.status = 'active'
  )
$$;

CREATE OR REPLACE FUNCTION private.can_write_workspace(p_workspace_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM private.workspace_memberships AS wm
    WHERE wm.workspace_id = p_workspace_id
      AND wm.user_id = (SELECT auth.uid())
      AND wm.status = 'active'
      AND wm.role IN ('owner','admin','manager','operator')
  )
$$;

REVOKE ALL ON FUNCTION private.is_workspace_member(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION private.can_write_workspace(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_workspace_member(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_write_workspace(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION auth.uid() TO authenticated;

CREATE TABLE public.tenant_accounts (
  workspace_id uuid NOT NULL REFERENCES public.workspaces(id),
  id uuid NOT NULL,
  name text NOT NULL,
  PRIMARY KEY (workspace_id, id)
);

CREATE TABLE public.tenant_contacts (
  workspace_id uuid NOT NULL REFERENCES public.workspaces(id),
  id uuid NOT NULL,
  account_id uuid NOT NULL,
  full_name text NOT NULL,
  PRIMARY KEY (workspace_id, id),
  CONSTRAINT tenant_contacts_account_same_workspace_fk
    FOREIGN KEY (workspace_id, account_id)
    REFERENCES public.tenant_accounts(workspace_id, id)
);

ALTER TABLE public.tenant_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tenant_contacts ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_accounts_select_member
ON public.tenant_accounts FOR SELECT TO authenticated
USING ((SELECT private.is_workspace_member(workspace_id)));

CREATE POLICY tenant_accounts_insert_writer
ON public.tenant_accounts FOR INSERT TO authenticated
WITH CHECK ((SELECT private.can_write_workspace(workspace_id)));

CREATE POLICY tenant_accounts_update_writer
ON public.tenant_accounts FOR UPDATE TO authenticated
USING ((SELECT private.can_write_workspace(workspace_id)))
WITH CHECK ((SELECT private.can_write_workspace(workspace_id)));

CREATE POLICY tenant_contacts_select_member
ON public.tenant_contacts FOR SELECT TO authenticated
USING ((SELECT private.is_workspace_member(workspace_id)));

CREATE POLICY tenant_contacts_insert_writer
ON public.tenant_contacts FOR INSERT TO authenticated
WITH CHECK ((SELECT private.can_write_workspace(workspace_id)));

CREATE POLICY tenant_contacts_update_writer
ON public.tenant_contacts FOR UPDATE TO authenticated
USING ((SELECT private.can_write_workspace(workspace_id)))
WITH CHECK ((SELECT private.can_write_workspace(workspace_id)));

GRANT SELECT, INSERT, UPDATE ON public.tenant_accounts, public.tenant_contacts TO authenticated;

INSERT INTO public.workspaces(id, name) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'Workspace A'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'Workspace B');

INSERT INTO private.workspace_memberships(workspace_id,user_id,role,status) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','owner','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','analyst','active');

INSERT INTO public.tenant_accounts(workspace_id,id,name) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaa0000-0000-4000-8000-000000000001','Account A'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','bbbb0000-0000-4000-8000-000000000001','Account B');

INSERT INTO public.tenant_contacts(workspace_id,id,account_id,full_name) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaa0000-0000-4000-8000-000000000002','aaaa0000-0000-4000-8000-000000000001','Contact A'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','bbbb0000-0000-4000-8000-000000000002','bbbb0000-0000-4000-8000-000000000001','Contact B');

-- User A can read only workspace A.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
DO $$
BEGIN
  IF (SELECT count(*) FROM public.tenant_accounts) <> 1 THEN
    RAISE EXCEPTION 'FAIL: user A can see rows outside workspace A';
  END IF;
  IF (SELECT name FROM public.tenant_accounts LIMIT 1) <> 'Account A' THEN
    RAISE EXCEPTION 'FAIL: user A received the wrong workspace row';
  END IF;
  UPDATE public.tenant_accounts
  SET name='stolen'
  WHERE workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
  IF (SELECT name FROM public.tenant_accounts WHERE workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') <> 'Account A' THEN
    RAISE EXCEPTION 'FAIL: cross-workspace update changed visible data';
  END IF;
  BEGIN
    INSERT INTO public.tenant_accounts(workspace_id,id,name)
    VALUES ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','aaaa0000-0000-4000-8000-000000000003','Injected');
    RAISE EXCEPTION 'FAIL: cross-workspace insert unexpectedly succeeded';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  BEGIN
    UPDATE public.tenant_accounts
    SET workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
    WHERE workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
      AND id='aaaa0000-0000-4000-8000-000000000001';
    RAISE EXCEPTION 'FAIL: workspace reassignment unexpectedly succeeded';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  BEGIN
    INSERT INTO public.tenant_contacts(workspace_id,id,account_id,full_name)
    VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaa0000-0000-4000-8000-000000000004',
            'bbbb0000-0000-4000-8000-000000000001','Cross-tenant link');
    RAISE EXCEPTION 'FAIL: cross-workspace foreign key unexpectedly succeeded';
  EXCEPTION WHEN foreign_key_violation THEN
    NULL;
  END;
END $$;
RESET ROLE;

-- An analyst may read but cannot write.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
DO $$
BEGIN
  IF (SELECT count(*) FROM public.tenant_accounts) <> 1 THEN
    RAISE EXCEPTION 'FAIL: analyst cannot read assigned workspace';
  END IF;
  BEGIN
    INSERT INTO public.tenant_accounts(workspace_id,id,name)
    VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaa0000-0000-4000-8000-000000000005','Analyst write');
    RAISE EXCEPTION 'FAIL: analyst unexpectedly wrote a tenant row';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END $$;
RESET ROLE;

-- Role matrix, status revocation and separation of personal finance details.
INSERT INTO private.workspace_memberships(workspace_id,user_id,role,status) VALUES
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','44444444-4444-4444-8444-444444444444','admin','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','55555555-5555-4555-8555-555555555555','manager','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','66666666-6666-4666-8666-666666666666','operator','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','77777777-7777-4777-8777-777777777777','finance_viewer','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','88888888-8888-4888-8888-888888888888','operator','invited'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','99999999-9999-4999-8999-999999999999','owner','suspended');

SET LOCAL ROLE authenticated;
DO $$
DECLARE
  v_user uuid;
  v_index integer := 10;
BEGIN
  FOREACH v_user IN ARRAY ARRAY[
    '44444444-4444-4444-8444-444444444444'::uuid,
    '55555555-5555-4555-8555-555555555555'::uuid,
    '66666666-6666-4666-8666-666666666666'::uuid
  ] LOOP
    PERFORM set_config('request.jwt.claim.sub',v_user::text,true);
    INSERT INTO public.tenant_accounts(workspace_id,id,name)
    VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
            ('aaaa0000-0000-4000-8000-' || lpad(v_index::text,12,'0'))::uuid,
            'Role writer ' || v_index);
    v_index := v_index + 1;
  END LOOP;
END $$;
RESET ROLE;

CREATE TABLE public.tenant_personal_finance_profiles (
  user_id uuid PRIMARY KEY,
  tax_residence text NOT NULL
);
ALTER TABLE public.tenant_personal_finance_profiles ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_personal_finance_owner_only
ON public.tenant_personal_finance_profiles FOR SELECT TO authenticated
USING ((SELECT auth.uid()) = user_id);
GRANT SELECT ON public.tenant_personal_finance_profiles TO authenticated;
INSERT INTO public.tenant_personal_finance_profiles(user_id,tax_residence)
VALUES ('11111111-1111-4111-8111-111111111111','private-test-value');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','77777777-7777-4777-8777-777777777777',true);
DO $$
BEGIN
  IF (SELECT count(*) FROM public.tenant_accounts) <> 4 THEN
    RAISE EXCEPTION 'FAIL: finance_viewer cannot read workspace summaries';
  END IF;
  IF (SELECT count(*) FROM public.tenant_personal_finance_profiles) <> 0 THEN
    RAISE EXCEPTION 'FAIL: finance_viewer can read another member personal finance profile';
  END IF;
  BEGIN
    INSERT INTO public.tenant_accounts(workspace_id,id,name)
    VALUES ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaa0000-0000-4000-8000-000000000020','Finance viewer write');
    RAISE EXCEPTION 'FAIL: finance_viewer unexpectedly wrote a tenant row';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  BEGIN
    PERFORM count(*) FROM private.workspace_memberships;
    RAISE EXCEPTION 'FAIL: authenticated can directly read private membership table';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END $$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','88888888-8888-4888-8888-888888888888',true);
DO $$
BEGIN
  IF (SELECT count(*) FROM public.tenant_accounts) <> 0 THEN
    RAISE EXCEPTION 'FAIL: invited but unaccepted user can read workspace';
  END IF;
END $$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','99999999-9999-4999-8999-999999999999',true);
DO $$
BEGIN
  IF (SELECT count(*) FROM public.tenant_accounts) <> 0 THEN
    RAISE EXCEPTION 'FAIL: suspended member can read workspace';
  END IF;
END $$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
DO $$
BEGIN
  IF (SELECT count(*) FROM public.tenant_accounts) <> 1 THEN
    RAISE EXCEPTION 'FAIL: user B cannot see only workspace B';
  END IF;
  IF (SELECT count(*) FROM public.tenant_personal_finance_profiles) <> 0 THEN
    RAISE EXCEPTION 'FAIL: user B can read user A personal finance profile';
  END IF;
END $$;
RESET ROLE;

-- User A loses access immediately after membership removal.
DELETE FROM private.workspace_memberships
WHERE workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
  AND user_id='11111111-1111-4111-8111-111111111111';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
DO $$
BEGIN
  IF (SELECT count(*) FROM public.tenant_accounts) <> 0 THEN
    RAISE EXCEPTION 'FAIL: removed member retained workspace access';
  END IF;
END $$;
RESET ROLE;

ROLLBACK;
