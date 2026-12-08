-- G12: exact workspace identity draft is safe to re-apply in a disposable database.
-- Also proves existing profile provisioning remains intact and no duplicate objects appear.
\set ON_ERROR_STOP on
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
CREATE OR REPLACE FUNCTION auth.uid()
RETURNS uuid LANGUAGE sql STABLE SET search_path = ''
AS $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
GRANT USAGE ON SCHEMA auth TO authenticated;
GRANT EXECUTE ON FUNCTION auth.uid() TO authenticated;

CREATE TABLE public.profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  full_name text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.profiles(id,full_name)
  VALUES (NEW.id, coalesce(NEW.raw_user_meta_data ->> 'full_name',''))
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END
$$;
CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

CREATE TABLE public.directions (
  id uuid PRIMARY KEY,
  code text NOT NULL UNIQUE,
  name text NOT NULL
);
GRANT SELECT ON public.directions TO authenticated;

-- Apply the exact draft twice. Its policies/triggers are replaced, not duplicated.
\ir ../docs/sql/WORKSPACE-IDENTITY-CORE-DRAFT.sql
\ir ../docs/sql/WORKSPACE-IDENTITY-CORE-DRAFT.sql

DO $assert$
DECLARE
  v_count integer;
BEGIN
  SELECT count(*) INTO v_count
  FROM pg_trigger
  WHERE tgrelid='auth.users'::regclass AND NOT tgisinternal
    AND tgname IN ('on_auth_user_created','on_auth_user_created_workspace');
  IF v_count <> 2 THEN RAISE EXCEPTION 'FAIL: existing profile trigger was lost or workspace trigger duplicated'; END IF;

  SELECT count(*) INTO v_count FROM pg_class c
  JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE (n.nspname='public' AND c.relname IN ('workspaces','workspace_direction_access'))
     OR (n.nspname='private' AND c.relname='workspace_memberships');
  IF v_count <> 3 THEN RAISE EXCEPTION 'FAIL: identity tables missing or duplicated'; END IF;

  SELECT count(*) INTO v_count
  FROM pg_policies
  WHERE (schemaname='public' AND tablename IN ('workspaces','workspace_direction_access'));
  IF v_count <> 5 THEN RAISE EXCEPTION 'FAIL: expected identity RLS policies missing or duplicated'; END IF;

  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.workspaces'::regclass)
     OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='private.workspace_memberships'::regclass)
     OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.workspace_direction_access'::regclass)
  THEN RAISE EXCEPTION 'FAIL: identity table RLS not enabled'; END IF;
END
$assert$;

INSERT INTO auth.users(id,raw_user_meta_data) VALUES
 ('11111111-1111-4111-8111-111111111111','{"full_name":"Staging Owner"}');

DO $assert$
BEGIN
  IF (SELECT count(*) FROM public.profiles) <> 1 THEN
    RAISE EXCEPTION 'FAIL: existing profile trigger stopped working';
  END IF;
  IF (SELECT count(*) FROM public.workspaces) <> 1 THEN
    RAISE EXCEPTION 'FAIL: workspace trigger did not provision exactly one workspace';
  END IF;
  IF (SELECT count(*) FROM private.workspace_memberships) <> 1 THEN
    RAISE EXCEPTION 'FAIL: workspace trigger did not provision exactly one owner membership';
  END IF;
END
$assert$;

ROLLBACK;
