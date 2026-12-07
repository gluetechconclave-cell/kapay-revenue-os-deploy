import { signAffiliateGatewayRequest } from "../../../../supabase/functions/_shared/affiliate-gateway-auth.ts";

export interface Env {
  SUPABASE_FUNCTION_URL: string;
  AFFILIATE_GATEWAY_HMAC_SECRET: string;
  AFFILIATE_RATE_LIMITER: {
    limit(options: { key: string }): Promise<{ success: boolean }>;
  };
}

const responseHeaders = {
  "Cache-Control": "no-store",
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
};

function json(body: Record<string, string>, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...responseHeaders, "Content-Type": "application/json" },
  });
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method !== "GET") return json({ error: "method_not_allowed" }, 405);
    if (!env.SUPABASE_FUNCTION_URL || !env.AFFILIATE_GATEWAY_HMAC_SECRET) {
      return json({ error: "gateway_not_configured" }, 503);
    }
    if (!env.AFFILIATE_RATE_LIMITER) {
      return json({ error: "rate_limiter_not_configured" }, 503);
    }

    const incoming = new URL(request.url);
    const trackingId = incoming.pathname.split("/").filter(Boolean).at(-1) || "";
    if (!/^[A-Za-z0-9_-]{8,80}$/.test(trackingId)) {
      return json({ error: "invalid_tracking_id" }, 400);
    }

    // The address is used transiently as a rate-limit key and is not persisted by this Worker.
    const clientAddress = request.headers.get("cf-connecting-ip");
    if (!clientAddress) return json({ error: "client_address_unavailable" }, 503);

    let rateLimit: { success: boolean };
    try {
      rateLimit = await env.AFFILIATE_RATE_LIMITER.limit({ key: clientAddress });
    } catch {
      return json({ error: "rate_limiter_unavailable" }, 503);
    }
    if (!rateLimit.success) return json({ error: "rate_limited" }, 429);

    const timestamp = String(Math.floor(Date.now() / 1000));
    let signature: string;
    try {
      signature = await signAffiliateGatewayRequest(
        env.AFFILIATE_GATEWAY_HMAC_SECRET,
        timestamp,
        trackingId,
      );
    } catch {
      return json({ error: "gateway_signing_failed" }, 503);
    }

    let upstream: URL;
    try {
      upstream = new URL(
        `${encodeURIComponent(trackingId)}`,
        env.SUPABASE_FUNCTION_URL.endsWith("/")
          ? env.SUPABASE_FUNCTION_URL
          : `${env.SUPABASE_FUNCTION_URL}/`,
      );
      if (upstream.protocol !== "https:" || !upstream.hostname.endsWith(".supabase.co")) {
        return json({ error: "invalid_upstream_configuration" }, 503);
      }
    } catch {
      return json({ error: "invalid_upstream_configuration" }, 503);
    }

    const headers = new Headers({
      "x-kapay-timestamp": timestamp,
      "x-kapay-signature": signature,
    });
    for (const name of ["cf-ipcountry", "user-agent", "referer"]) {
      const value = request.headers.get(name);
      if (value) headers.set(name, value.slice(0, 512));
    }

    try {
      const response = await fetch(upstream, {
        method: "GET",
        headers,
        redirect: "manual",
      });
      if (response.status >= 300 && response.status < 400) {
        const location = response.headers.get("location");
        if (!location) return json({ error: "upstream_redirect_invalid" }, 502);
        return new Response(null, {
          status: 302,
          headers: { ...responseHeaders, Location: location },
        });
      }
      if (!response.ok) {
        return json({ error: "tracking_unavailable" }, response.status === 404 ? 404 : 503);
      }
      return json({ error: "upstream_response_invalid" }, 502);
    } catch {
      return json({ error: "tracking_unavailable" }, 503);
    }
  },
};
