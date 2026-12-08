# G60 — Account/contact isolation acceptance matrix

This is a test specification, not executed test evidence. Run only against a disposable staging database with two controlled authenticated users after the owner selects the sharing model.

| Actor / scenario | Owner-only | Direction-shared | Workspace-shared |
|---|---|---|---|
| User A reads own account/contact | allow | allow only with direction membership | allow only with active workspace membership |
| User B reads A's private account/contact | deny | deny unless mapped direction is shared | deny unless same workspace membership |
| Same direction member reads mapped entity | deny unless creator | allow | allow only if same workspace |
| Different direction member reads unmapped entity | deny | deny | allow only if same workspace |
| Same workspace member reads entity | deny unless creator | only if direction mapping grants access | allow |
| Cross-workspace user reads entity | deny | deny unless explicit mapping crosses tenant (should be prohibited) | deny |
| User creates account/contact | creator becomes authenticated actor | requires explicit editable direction mapping | requires active workspace + create permission |
| User updates entity to another owner/workspace/direction | deny | deny unless authorized mapping change | deny unless authorized workspace transfer workflow |
| Contact references account user cannot read | deny | deny | deny |
| Contact references account in another workspace | n/a | prohibit unless explicit shared mapping | deny via composite FK/constraint |
| Lead/opportunity in direction X links entity mapped only to Y | n/a | deny | deny if workspaces differ |
| Anonymous caller | deny | deny | deny |
| Admin | explicit audited override | explicit audited override | explicit audited override |
| Historical row with NULL created_by | quarantine/manual resolution | require explicit mapping | require explicit workspace assignment |

## Test mechanics

- Use distinct JWTs for User A and User B; do not simulate with a caller-supplied user ID.
- Assert both SELECT visibility and mutation denial. For UPDATE, assert that changing owner/workspace/direction is rejected by WITH CHECK.
- Test direct PostgREST access, not only UI filtering.
- Test linked rows in both directions: a permitted parent must not expose an unpermitted child and a child must not disclose a parent outside the caller's scope.
- Include anon, active/inactive memberships, revoked memberships, admin, null ownership, and duplicate/missing mapping cases.
- Record expected SQLSTATE/API behavior and verify zero-row updates are not misreported as success.
- Do not use production data or production credentials.
