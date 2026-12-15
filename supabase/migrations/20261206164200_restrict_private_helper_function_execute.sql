-- Restrict internal SECURITY DEFINER helper functions to authenticated sessions.
-- The private schema is not exposed to the REST API; this additionally removes
-- inherited PUBLIC/anon EXECUTE privileges while preserving RLS policy calls.
REVOKE EXECUTE ON FUNCTION private.can_edit_any_direction() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION private.can_edit_direction(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION private.has_direction_access(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION private.is_admin() FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION private.can_edit_any_direction() TO authenticated;
GRANT EXECUTE ON FUNCTION private.can_edit_direction(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.has_direction_access(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION private.is_admin() TO authenticated;
