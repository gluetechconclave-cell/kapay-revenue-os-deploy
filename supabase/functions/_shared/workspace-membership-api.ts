export type MembershipAction =
  | { action: "invite"; workspace_id: string; email: string; role: "admin" | "manager" | "operator" | "analyst" | "finance_viewer" }
  | { action: "list"; workspace_id: string }
  | { action: "list_invitations"; workspace_id: string }
  | { action: "accept"; token: string }
  | { action: "revoke"; workspace_id: string; invitation_id: string; reason_code: string }
  | { action: "member_update"; workspace_id: string; target_user_id: string; new_role: "admin" | "manager" | "operator" | "analyst" | "finance_viewer"; new_status: "active" | "suspended"; reason_code: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const ROLES = new Set(["admin", "manager", "operator", "analyst", "finance_viewer"]);
const REASONS = /^[A-Za-z0-9_.-]{2,64}$/;

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}
function isUuid(value: unknown): value is string {
  return typeof value === "string" && UUID.test(value);
}
function isReason(value: unknown): value is string {
  return typeof value === "string" && REASONS.test(value);
}

export function parseMembershipAction(value: unknown): MembershipAction | null {
  if (!isRecord(value) || typeof value.action !== "string") return null;
  switch (value.action) {
    case "invite": {
      if (!isUuid(value.workspace_id) || typeof value.email !== "string" ||
        value.email.length > 320 || value.email.trim().length < 3 ||
        !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value.email.trim()) ||
        typeof value.role !== "string" || !ROLES.has(value.role)) return null;
      return {
        action: "invite",
        workspace_id: value.workspace_id,
        email: value.email.trim().toLowerCase(),
        role: value.role as "admin" | "manager" | "operator" | "analyst" | "finance_viewer",
      };
    }
    case "list":
      if (!isUuid(value.workspace_id)) return null;
      return { action: "list", workspace_id: value.workspace_id };
    case "list_invitations":
      if (!isUuid(value.workspace_id)) return null;
      return { action: "list_invitations", workspace_id: value.workspace_id };
    case "accept":
      if (typeof value.token !== "string" || value.token.length < 32 || value.token.length > 512) return null;
      return { action: "accept", token: value.token };
    case "revoke":
      if (!isUuid(value.workspace_id) || !isUuid(value.invitation_id) || !isReason(value.reason_code)) return null;
      return { action: "revoke", workspace_id: value.workspace_id, invitation_id: value.invitation_id, reason_code: value.reason_code };
    case "member_update":
      if (!isUuid(value.workspace_id) || !isUuid(value.target_user_id) ||
        typeof value.new_role !== "string" || !ROLES.has(value.new_role) ||
        (value.new_status !== "active" && value.new_status !== "suspended") ||
        !isReason(value.reason_code)) return null;
      return {
        action: "member_update",
        workspace_id: value.workspace_id,
        target_user_id: value.target_user_id,
        new_role: value.new_role as "admin" | "manager" | "operator" | "analyst" | "finance_viewer",
        new_status: value.new_status,
        reason_code: value.reason_code,
      };
    default:
      return null;
  }
}

export function createInvitationToken(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

export async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export function buildInvitationUrl(appBaseUrl: string, token: string): string {
  const base = new URL(appBaseUrl);
  if (base.protocol !== "https:" || base.username || base.password || base.search || base.hash) {
    throw new Error("invalid_app_base_url");
  }
  const url = new URL("/workspace-invite", base.origin);
  url.searchParams.set("token", token);
  return url.toString();
}
