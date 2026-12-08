import {
  buildInvitationUrl,
  createInvitationToken,
  parseMembershipAction,
  sha256Hex,
} from "../_shared/workspace-membership-api.ts";

const MAX_BODY_BYTES = 8192;
const json = (body: unknown, status: number, origin: string | null) => {
  const headers = new Headers({
    "Content-Type": "application/json",
    "Cache-Control": "no-store",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
    "Vary": "Origin",
  });
  if (origin) {
    headers.set("Access-Control-Allow-Origin", origin);
    headers.set("Access-Control-Allow-Methods", "POST, OPTIONS");
    headers.set("Access-Control-Allow-Headers", "authorization, content-type");
  }
  return new Response(JSON.stringify(body), { status, headers });
};

Deno.serve(async (req: Request) => {
  const configuredOrigin = Deno.env.get("APP_BASE_URL") || "";
  let appOrigin: string;
  try {
    const base = new URL(configuredOrigin);
    if (base.protocol !== "https:" || base.username || base.password || base.search || base.hash) {
      return json({ error: "service_unavailable" }, 503, null);
    }
    appOrigin = base.origin;
  } catch {
    return json({ error: "service_unavailable" }, 503, null);
  }

  const origin = req.headers.get("origin");
  if (origin && origin !== appOrigin) return json({ error: "origin_not_allowed" }, 403, null);
  if (req.method === "OPTIONS") {
    if (origin && origin !== appOrigin) return new Response(null, { status: 403 });
    return new Response(null, {
      status: 204,
      headers: {
        "Access-Control-Allow-Origin": appOrigin,
        "Access-Control-Allow-Methods": "POST, OPTIONS",
        "Access-Control-Allow-Headers": "authorization, content-type",
        "Cache-Control": "no-store",
        "Vary": "Origin",
      },
    });
  }
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405, origin ? appOrigin : null);

  const projectUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const authorization = req.headers.get("authorization") || "";
  if (!projectUrl || !anonKey || !/^Bearer\s+\S+$/i.test(authorization)) {
    return json({ error: "unauthorized" }, 401, origin ? appOrigin : null);
  }

  // Verify the caller's access token with Supabase Auth. Never use service_role.
  let userResponse: Response;
  try {
    userResponse = await fetch(new URL("/auth/v1/user", projectUrl), {
      headers: { apikey: anonKey, Authorization: authorization },
    });
  } catch {
    return json({ error: "authentication_unavailable" }, 503, origin ? appOrigin : null);
  }
  if (!userResponse.ok) return json({ error: "unauthorized" }, 401, origin ? appOrigin : null);

  const contentType = req.headers.get("content-type") || "";
  if (!contentType.toLowerCase().includes("application/json")) {
    return json({ error: "content_type_must_be_json" }, 415, origin ? appOrigin : null);
  }
  const declaredLength = Number(req.headers.get("content-length") || "0");
  if (declaredLength > MAX_BODY_BYTES) return json({ error: "request_too_large" }, 413, origin ? appOrigin : null);

  let payload: unknown;
  try {
    const raw = await req.text();
    if (new TextEncoder().encode(raw).byteLength > MAX_BODY_BYTES) {
      return json({ error: "request_too_large" }, 413, origin ? appOrigin : null);
    }
    payload = JSON.parse(raw);
  } catch {
    return json({ error: "invalid_request" }, 400, origin ? appOrigin : null);
  }
  const action = parseMembershipAction(payload);
  if (!action) return json({ error: "invalid_request" }, 400, origin ? appOrigin : null);

  const rpc = async (name: string, args: Record<string, unknown>) => {
    const response = await fetch(new URL(`/rest/v1/rpc/${name}`, projectUrl), {
      method: "POST",
      headers: {
        apikey: anonKey,
        Authorization: authorization,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(args),
    });
    if (!response.ok) throw new Error("membership_operation_unavailable");
    return await response.json().catch(() => null);
  };

  // Durable database-backed quota. Fail closed if the limiter contract is absent.
  // Workspace actions are authorized inside the limiter before consuming the shared bucket.
  let rateAllowed: unknown;
  try {
    rateAllowed = await rpc("consume_workspace_api_rate_limit", {
      p_action: action.action,
      p_workspace_id: action.action === "accept" ? null : action.workspace_id,
    });
  } catch {
    return json({ error: "rate_limit_unavailable" }, 503, origin ? appOrigin : null);
  }
  if (rateAllowed !== true) {
    const limited = json({ error: "rate_limit_or_access_unavailable" }, 429, origin ? appOrigin : null);
    limited.headers.set("Retry-After", action.action === "invite" ? "3600" : "60");
    return limited;
  }

  try {
    if (action.action === "list") {
      const members = await rpc("list_workspace_members", { p_workspace_id: action.workspace_id });
      return json({ ok: true, members }, 200, origin ? appOrigin : null);
    }
    if (action.action === "list_invitations") {
      const invitations = await rpc("list_workspace_invitations", { p_workspace_id: action.workspace_id });
      return json({ ok: true, invitations }, 200, origin ? appOrigin : null);
    }
    if (action.action === "invite") {
      const token = createInvitationToken();
      const tokenHash = await sha256Hex(token);
      const expiresAt = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString();
      const invitationId = await rpc("create_workspace_invitation", {
        p_workspace_id: action.workspace_id,
        p_email: action.email,
        p_role: action.role,
        p_token_hash: tokenHash,
        p_expires_at: expiresAt,
      });
      return json({
        ok: true,
        invitation_id: invitationId,
        invitation_url: buildInvitationUrl(configuredOrigin, token),
        expires_at: expiresAt,
        delivery: "manual",
      }, 201, origin ? appOrigin : null);
    }
    if (action.action === "accept") {
      const result = await rpc("accept_workspace_invitation", { p_token: action.token });
      return json({ ok: true, membership: result }, 200, origin ? appOrigin : null);
    }
    if (action.action === "revoke") {
      await rpc("revoke_workspace_invitation", {
        p_workspace_id: action.workspace_id,
        p_invitation_id: action.invitation_id,
        p_reason_code: action.reason_code,
      });
      return json({ ok: true }, 200, origin ? appOrigin : null);
    }
    await rpc("manage_workspace_member", {
      p_workspace_id: action.workspace_id,
      p_target_user_id: action.target_user_id,
      p_new_role: action.new_role,
      p_new_status: action.new_status,
      p_reason_code: action.reason_code,
    });
    return json({ ok: true }, 200, origin ? appOrigin : null);
  } catch {
    // Do not forward PostgREST details, SQL text, token data or email to the client.
    return json({ error: "membership_operation_unavailable" }, 409, origin ? appOrigin : null);
  }
});
