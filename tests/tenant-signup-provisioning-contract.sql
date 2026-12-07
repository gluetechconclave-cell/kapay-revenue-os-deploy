-- Disposable contract test for signup provisioning. Not a live Supabase migration.
BEGIN;

CREATE ROLE authenticated NOLOGIN;
CREATE ROLE anon NOLOGIN;

CREATE SCHEMA auth;
CREATE SCHEMA private;

CREATE TABLE auth.users (
  id uuid PRIMARY KEY,
  raw_user_meta_data jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  full_name text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.workspaces (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  kind text NOT NULL CHECK (kind IN ('personal','organization')),
  owner_user_id uuid NOT NULL REFERENCES auth.users(id),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX workspaces_one_personal_per_owner
ON public.workspaces(owner_user_id)
WHERE kind='personal';

CREATE TABLE private.workspace_memberships (
  workspace_id uuid NOT NULL REFERENCES public.workspaces(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('owner','admin','manager','operator','analyst','finance_viewer')),
  status text NOT NULL CHECK (status IN ('invited','active','suspended')),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (workspace_id,user_id)
);

ALTER TABLE private.workspace_memberships ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.workspace_memberships FROM PUBLIC, anon, authenticated;

-- Model the existing profile trigger; the new workspace trigger is additive.
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.profiles(id,full_name)
  VALUES (NEW.id, NEW.raw_user_meta_data ->> 'full_name')
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END
$$;

REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER on_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

CREATE OR REPLACE FUNCTION private.ensure_personal_workspace(p_user_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_workspace_id uuid;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user_id) THEN
    RAISE EXCEPTION 'Auth user does not exist';
  END IF;

  INSERT INTO public.workspaces(name,kind,owner_user_id)
  VALUES ('Personal workspace','personal',p_user_id)
  ON CONFLICT (owner_user_id) WHERE kind='personal' DO NOTHING
  RETURNING id INTO v_workspace_id;

  IF v_workspace_id IS NULL THEN
    SELECT id INTO v_workspace_id
    FROM public.workspaces
    WHERE owner_user_id=p_user_id AND kind='personal';
  END IF;

  IF v_workspace_id IS NULL THEN
    RAISE EXCEPTION 'Personal workspace provisioning failed';
  END IF;

  INSERT INTO private.workspace_memberships(workspace_id,user_id,role,status)
  VALUES (v_workspace_id,p_user_id,'owner','active')
  ON CONFLICT (workspace_id,user_id) DO NOTHING;

  RETURN v_workspace_id;
END
$$;

CREATE OR REPLACE FUNCTION private.provision_workspace_after_signup()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM private.ensure_personal_workspace(NEW.id);
  RETURN NEW;
END
$$;

REVOKE ALL ON FUNCTION private.ensure_personal_workspace(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.provision_workspace_after_signup() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER on_auth_user_created_workspace
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION private.provision_workspace_after_signup();

-- First signup runs both triggers in the same Auth transaction.
INSERT INTO auth.users(id,raw_user_meta_data)
VALUES ('11111111-1111-4111-8111-111111111111','{"full_name":"Test Owner"}');

DO $$
DECLARE
  v_workspace_id uuid;
BEGIN
  IF (SELECT count(*) FROM public.profiles WHERE id='11111111-1111-4111-8111-111111111111') <> 1 THEN
    RAISE EXCEPTION 'FAIL: existing profile trigger did not run';
  END IF;
  IF (SELECT count(*) FROM public.workspaces WHERE owner_user_id='11111111-1111-4111-8111-111111111111' AND kind='personal') <> 1 THEN
    RAISE EXCEPTION 'FAIL: signup did not create exactly one personal workspace';
  END IF;
  IF (SELECT count(*) FROM private.workspace_memberships WHERE user_id='11111111-1111-4111-8111-111111111111' AND role='owner' AND status='active') <> 1 THEN
    RAISE EXCEPTION 'FAIL: signup did not create exactly one active owner membership';
  END IF;

  SELECT id INTO v_workspace_id FROM public.workspaces
  WHERE owner_user_id='11111111-1111-4111-8111-111111111111' AND kind='personal';

  -- Repeated provisioning must not duplicate or silently demote/reactivate membership.
  PERFORM private.ensure_personal_workspace('11111111-1111-4111-8111-111111111111');
  PERFORM private.ensure_personal_workspace('11111111-1111-4111-8111-111111111111');

  IF (SELECT count(*) FROM public.workspaces WHERE owner_user_id='11111111-1111-4111-8111-111111111111' AND kind='personal') <> 1 THEN
    RAISE EXCEPTION 'FAIL: repeated provisioning duplicated personal workspace';
  END IF;
  IF (SELECT id FROM public.workspaces WHERE owner_user_id='11111111-1111-4111-8111-111111111111' AND kind='personal') <> v_workspace_id THEN
    RAISE EXCEPTION 'FAIL: repeated provisioning changed workspace identity';
  END IF;
  IF (SELECT count(*) FROM private.workspace_memberships WHERE workspace_id=v_workspace_id AND user_id='11111111-1111-4111-8111-111111111111') <> 1 THEN
    RAISE EXCEPTION 'FAIL: repeated provisioning duplicated membership';
  END IF;
END $$;

-- A second signup gets a separate workspace; no data or membership is shared.
INSERT INTO auth.users(id,raw_user_meta_data)
VALUES ('22222222-2222-4222-8222-222222222222','{"full_name":"Test Member"}');

DO $$
BEGIN
  IF (SELECT count(*) FROM public.workspaces) <> 2 THEN
    RAISE EXCEPTION 'FAIL: second signup did not create a separate workspace';
  END IF;
  IF EXISTS (
    SELECT 1 FROM private.workspace_memberships a
    JOIN private.workspace_memberships b ON a.workspace_id=b.workspace_id
    WHERE a.user_id='11111111-1111-4111-8111-111111111111'
      AND b.user_id='22222222-2222-4222-8222-222222222222'
  ) THEN
    RAISE EXCEPTION 'FAIL: separate signups were assigned to the same personal workspace';
  END IF;
END $$;

DO $$
BEGIN
  IF has_function_privilege('authenticated','private.ensure_personal_workspace(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: authenticated can directly execute privileged provisioning helper';
  END IF;
  IF has_function_privilege('anon','private.ensure_personal_workspace(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: anon can directly execute privileged provisioning helper';
  END IF;
END $$;

ROLLBACK;
