-- Disposable CI contract for public-schema default ACL hardening.
-- Requires a superuser PostgreSQL test database. Entire test rolls back.
\set ON_ERROR_STOP on
BEGIN;

DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN
    CREATE ROLE anon NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN
    CREATE ROLE authenticated NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN
    CREATE ROLE service_role NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='supabase_admin') THEN
    CREATE ROLE supabase_admin NOLOGIN;
  END IF;
END
$roles$;

-- Model the observed broad Production defaults for both object owners.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role;

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public
  GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public
  GRANT EXECUTE ON FUNCTIONS TO anon, authenticated, service_role;

-- Apply the exact draft's REVOKE statements.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON TABLES FROM anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON SEQUENCES FROM anon;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE EXECUTE ON FUNCTIONS FROM anon;

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public
  REVOKE ALL ON TABLES FROM anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public
  REVOKE ALL ON SEQUENCES FROM anon;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public
  REVOKE EXECUTE ON FUNCTIONS FROM anon;

-- Create representative objects as each owner, then inspect effective grants.
SET ROLE postgres;
CREATE TABLE public._default_acl_contract_postgres (id bigint);
CREATE SEQUENCE public._default_acl_contract_postgres_seq;
CREATE FUNCTION public._default_acl_contract_postgres_fn()
RETURNS integer LANGUAGE sql AS 'SELECT 1';
RESET ROLE;

GRANT CREATE ON SCHEMA public TO supabase_admin;
SET ROLE supabase_admin;
CREATE TABLE public._default_acl_contract_supabase_admin (id bigint);
CREATE SEQUENCE public._default_acl_contract_supabase_admin_seq;
CREATE FUNCTION public._default_acl_contract_supabase_admin_fn()
RETURNS integer LANGUAGE sql AS 'SELECT 1';
RESET ROLE;

DO $assert$
DECLARE
  v_object text;
BEGIN
  FOREACH v_object IN ARRAY ARRAY[
    'public._default_acl_contract_postgres',
    'public._default_acl_contract_supabase_admin'
  ] LOOP
    IF has_table_privilege('anon', v_object, 'SELECT')
       OR has_table_privilege('anon', v_object, 'INSERT')
       OR has_table_privilege('anon', v_object, 'UPDATE')
       OR has_table_privilege('anon', v_object, 'DELETE') THEN
      RAISE EXCEPTION 'FAIL: anon inherited table privileges on %', v_object;
    END IF;
  END LOOP;

  IF has_sequence_privilege('anon','public._default_acl_contract_postgres_seq','USAGE')
     OR has_sequence_privilege('anon','public._default_acl_contract_postgres_seq','SELECT')
     OR has_sequence_privilege('anon','public._default_acl_contract_postgres_seq','UPDATE')
     OR has_sequence_privilege('anon','public._default_acl_contract_supabase_admin_seq','USAGE')
     OR has_sequence_privilege('anon','public._default_acl_contract_supabase_admin_seq','SELECT')
     OR has_sequence_privilege('anon','public._default_acl_contract_supabase_admin_seq','UPDATE') THEN
    RAISE EXCEPTION 'FAIL: anon inherited sequence privileges';
  END IF;

  IF has_function_privilege('anon','public._default_acl_contract_postgres_fn()','EXECUTE')
     OR has_function_privilege('anon','public._default_acl_contract_supabase_admin_fn()','EXECUTE') THEN
    RAISE EXCEPTION 'FAIL: anon inherited function EXECUTE';
  END IF;

  -- This draft is intentionally narrow: existing authenticated/service defaults
  -- remain intact until a separate object-by-object privilege matrix is approved.
  IF NOT has_table_privilege('authenticated','public._default_acl_contract_postgres','SELECT')
     OR NOT has_table_privilege('service_role','public._default_acl_contract_postgres','SELECT')
     OR NOT has_table_privilege('authenticated','public._default_acl_contract_supabase_admin','SELECT')
     OR NOT has_table_privilege('service_role','public._default_acl_contract_supabase_admin','SELECT') THEN
    RAISE EXCEPTION 'FAIL: expected authenticated/service_role defaults were unintentionally removed';
  END IF;
END
$assert$;

ROLLBACK;
