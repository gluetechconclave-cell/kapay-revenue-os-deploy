-- DRAFT ONLY — not a timestamped Supabase migration.
-- Removes inherited anon privileges from FUTURE public objects for the two
-- object owners observed in Production's pg_default_acl catalog.
-- Review execution-role membership and run this only in isolated staging
-- after the migration-provenance recovery gate is cleared.
--
-- This deliberately does NOT change existing object ACLs, authenticated or
-- service_role defaults, Production schema/data, or migration history.
DO $preflight$
BEGIN
  IF NOT pg_has_role(current_user, 'postgres', 'MEMBER')
     AND current_user <> 'postgres' THEN
    RAISE EXCEPTION 'Cannot alter default privileges for postgres: execution role lacks membership';
  END IF;
  IF NOT pg_has_role(current_user, 'supabase_admin', 'MEMBER')
     AND current_user <> 'supabase_admin' THEN
    RAISE EXCEPTION 'Cannot alter default privileges for supabase_admin: execution role lacks membership';
  END IF;
END
$preflight$;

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

-- Post-change verification (run after applying in an isolated environment):
-- Inspect pg_default_acl joined to pg_roles/pg_namespace and aclexplode().
-- Assert no anon entries remain for defaclobjtype 'r', 'S', or 'f' for
-- either owner in schema public. Existing object ACLs are intentionally
-- outside this draft's scope.
