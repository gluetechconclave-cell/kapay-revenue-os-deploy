import {
  buildInvitationUrl,
  createInvitationToken,
  parseMembershipAction,
  sha256Hex,
} from "./workspace-membership-api.ts";

const workspace = "11111111-1111-4111-8111-111111111111";
const target = "22222222-2222-4222-8222-222222222222";

Deno.test("invite payload normalizes email and rejects owner role", () => {
  const parsed = parseMembershipAction({
    action: "invite", workspace_id: workspace, email: " Member@Example.test ",
    role: "operator",
  });
  if (!parsed || parsed.action !== "invite" || parsed.email !== "member@example.test") {
    throw new Error("invite payload was not normalized");
  }
  if (parseMembershipAction({
    action: "invite", workspace_id: workspace, email: "member@example.test", role: "owner",
  }) !== null) throw new Error("owner role must not be invitational");
});

Deno.test("acceptance token and member update payloads are bounded", () => {
  if (parseMembershipAction({ action: "accept", token: "short" }) !== null) {
    throw new Error("short token accepted");
  }
  const parsed = parseMembershipAction({
    action: "member_update", workspace_id: workspace, target_user_id: target,
    new_role: "analyst", new_status: "suspended", reason_code: "policy_review",
  });
  if (!parsed || parsed.action !== "member_update") throw new Error("valid member update rejected");
  if (parseMembershipAction({
    action: "member_update", workspace_id: workspace, target_user_id: target,
    new_role: "owner", new_status: "active", reason_code: "role_change",
  }) !== null) throw new Error("owner role transfer must be a separate workflow");
});

Deno.test("invitation token is high entropy URL-safe and hash is SHA-256 hex", async () => {
  const token = createInvitationToken();
  if (token.length !== 43 || !/^[A-Za-z0-9_-]+$/.test(token)) throw new Error("invalid token encoding");
  const hash = await sha256Hex(token);
  if (hash.length !== 64 || !/^[0-9a-f]{64}$/.test(hash)) throw new Error("invalid digest");
});

Deno.test("invite URL uses configured HTTPS origin and fixed acceptance path", () => {
  const url = buildInvitationUrl("https://kapay-revenue-os.pages.dev", "opaque-token");
  if (url !== "https://kapay-revenue-os.pages.dev/workspace-invite?token=opaque-token") {
    throw new Error("unexpected invitation URL");
  }
  let rejected = false;
  try { buildInvitationUrl("http://example.test", "opaque-token"); } catch { rejected = true; }
  if (!rejected) throw new Error("non-HTTPS invitation URL accepted");
});

Deno.test("member directory request requires a valid workspace UUID", () => {
  const parsed = parseMembershipAction({ action: "list", workspace_id: workspace });
  if (!parsed || parsed.action !== "list") throw new Error("valid member list request rejected");
  if (parseMembershipAction({ action: "list", workspace_id: "not-a-uuid" }) !== null) {
    throw new Error("invalid workspace UUID accepted");
  }
});

Deno.test("pending invitation directory request requires a valid workspace UUID", () => {
  const parsed = parseMembershipAction({ action: "list_invitations", workspace_id: workspace });
  if (!parsed || parsed.action !== "list_invitations") throw new Error("valid invitation list request rejected");
  if (parseMembershipAction({ action: "list_invitations", workspace_id: "invalid" }) !== null) {
    throw new Error("invalid invitation list workspace accepted");
  }
});
