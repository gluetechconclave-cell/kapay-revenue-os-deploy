import { assertEquals } from "jsr:@std/assert";
import {
  handleAffiliateClickIngress,
  type Env,
  type RateLimitBinding,
} from "./worker.ts";

function limiter(success = true): RateLimitBinding {
  return { limit: async () => ({ success }) };
}

function env(overrides: Partial<Env> = {}): Env {
  return {
    INGRESS_ENABLED: "true",
    INGRESS_TOKEN: "test-only-ingress-token",
    CLIENT_RATE_LIMITER: limiter(),
    LINK_RATE_LIMITER: limiter(),
    ...overrides,
  };
}

function request(url = "https://ingress.example/r?tid=0123456789abcdef") {
  return new Request(url, {
    headers: {
      "cf-connecting-ip": "203.0.113.10",
      "user-agent": "test-agent",
      "referer": "https://publisher.example/story?secret=discarded",
      "authorization": "Bearer should-not-forward",
      "x-forwarded-for": "198.51.100.77",
    },
  });
}

Deno.test("disabled ingress returns 503 without upstream calls", async () => {
  let called = false;
  const response = await handleAffiliateClickIngress(
    request(),
    env({ INGRESS_ENABLED: "false" }),
    async () => { called = true; return new Response(null, { status: 302 }); },
  );
  assertEquals(response.status, 503);
  assertEquals(called, false);
});

Deno.test("rejects wrong path, non-GET and duplicate or malformed tracking IDs", async () => {
  assertEquals((await handleAffiliateClickIngress(
    new Request("https://ingress.example/other?tid=0123456789abcdef"), env(),
  )).status, 404);
  assertEquals((await handleAffiliateClickIngress(
    new Request("https://ingress.example/r?tid=0123456789abcdef", { method: "POST" }), env(),
  )).status, 405);
  assertEquals((await handleAffiliateClickIngress(
    request("https://ingress.example/r?tid=0123456789abcdef&tid=abcdef0123456789"), env(),
  )).status, 400);
  assertEquals((await handleAffiliateClickIngress(
    request("https://ingress.example/r?tid=bad"), env(),
  )).status, 400);
  assertEquals((await handleAffiliateClickIngress(
    request("https://ingress.example/r?tid=0123456789abcdef&utm_source=unexpected"), env(),
  )).status, 400);
});

Deno.test("rate-limited client receives 429 and no upstream request", async () => {
  let called = false;
  const response = await handleAffiliateClickIngress(
    request(),
    env({ CLIENT_RATE_LIMITER: limiter(false) }),
    async () => { called = true; return new Response(null, { status: 302 }); },
  );
  assertEquals(response.status, 429);
  assertEquals(called, false);
});

Deno.test("rate limiter failure fails closed", async () => {
  const broken: RateLimitBinding = { limit: async () => { throw new Error("unavailable"); } };
  const response = await handleAffiliateClickIngress(
    request(), env({ LINK_RATE_LIMITER: broken }),
    async () => new Response(null, { status: 302 }),
  );
  assertEquals(response.status, 503);
});

Deno.test("forwards only opaque tracking ID, ingress token and bounded metadata; relays redirect", async () => {
  const captured: { url?: URL; init?: RequestInit } = {};
  const response = await handleAffiliateClickIngress(
    request(),
    env(),
    async (input, init) => {
      captured.url = new URL(String(input));
      captured.init = init || undefined;
      return new Response(null, {
        status: 302,
        headers: { Location: "https://merchant.example/item?sub_id=opaque-click-ref" },
      });
    },
  );
  assertEquals(response.status, 302);
  assertEquals(response.headers.get("location"), "https://merchant.example/item?sub_id=opaque-click-ref");
  assertEquals(captured.url?.origin, "https://oliyosohbvroweyywzhf.supabase.co");
  assertEquals(captured.url?.pathname, "/functions/v1/affiliate-click");
  assertEquals(captured.url?.searchParams.get("tid"), "0123456789abcdef");
  const forwarded = new Headers(captured.init?.headers);
  assertEquals(forwarded.get("x-kapay-ingress-token"), "test-only-ingress-token");
  assertEquals(forwarded.get("user-agent"), "test-agent");
  assertEquals(forwarded.get("referer"), "https://publisher.example/story");
  assertEquals(forwarded.get("authorization"), null);
  assertEquals(forwarded.get("x-forwarded-for"), null);
  assertEquals(captured.init?.redirect, "manual");
});

Deno.test("strips query, fragment and URL credentials from forwarded referrer", async () => {
  const captured: { headers?: Headers } = {};
  const req = new Request("https://ingress.example/r?tid=0123456789abcdef", {
    headers: {
      "cf-connecting-ip": "203.0.113.10",
      "referer": "https://user:password@publisher.example/story?session=secret#private",
    },
  });
  const response = await handleAffiliateClickIngress(
    req,
    env(),
    async (_input, init) => {
      captured.headers = new Headers(init?.headers);
      return new Response(null, {
        status: 302,
        headers: { Location: "https://merchant.example/" },
      });
    },
  );
  assertEquals(response.status, 302);
  assertEquals(captured.headers?.get("referer"), "https://publisher.example/story");
});

Deno.test("omits malformed or non-HTTP referrers", async () => {
  for (const referer of ["not a url", "javascript:alert(1)", "data:text/plain,secret"]) {
    const req = new Request("https://ingress.example/r?tid=0123456789abcdef", {
      headers: { "cf-connecting-ip": "203.0.113.10", referer },
    });
    let forwarded: Headers | undefined;
    const response = await handleAffiliateClickIngress(req, env(), async (_input, init) => {
      forwarded = new Headers(init?.headers);
      return new Response(null, {
        status: 302,
        headers: { Location: "https://merchant.example/" },
      });
    });
    assertEquals(response.status, 302);
    assertEquals(forwarded?.get("referer"), null);
  }
});

Deno.test("upstream errors are mapped to safe responses", async () => {
  const notFound = await handleAffiliateClickIngress(
    request(), env(), async () => new Response("private upstream details", { status: 404 }),
  );
  assertEquals(notFound.status, 404);
  assertEquals(await notFound.text(), JSON.stringify({ error: "Tracking link not found" }));
  const unavailable = await handleAffiliateClickIngress(
    request(), env(), async () => new Response("secret", { status: 500 }),
  );
  assertEquals(unavailable.status, 503);
});

Deno.test("rejects a missing or unsafe upstream Location", async () => {
  const missing = await handleAffiliateClickIngress(
    request(), env(), async () => new Response(null, { status: 302 }),
  );
  assertEquals(missing.status, 503);
  const unsafe = await handleAffiliateClickIngress(
    request(), env(), async () => new Response(null, {
      status: 302, headers: { Location: "http://merchant.example/" },
    }),
  );
  assertEquals(unsafe.status, 503);
});

Deno.test("requires Cloudflare client IP metadata and does not forward it", async () => {
  const req = new Request("https://ingress.example/r?tid=0123456789abcdef");
  const response = await handleAffiliateClickIngress(
    req, env(), async () => new Response(null, { status: 302 }),
  );
  assertEquals(response.status, 503);
});

Deno.test("uses keyed client rate-limit identifiers instead of raw IP addresses", async () => {
  const keys: string[] = [];
  const capture: RateLimitBinding = {
    limit: async ({ key }) => {
      keys.push(key);
      return { success: true };
    },
  };
  const response = await handleAffiliateClickIngress(
    request(),
    env({ CLIENT_RATE_LIMITER: capture, LINK_RATE_LIMITER: capture }),
    async () => new Response(null, {
      status: 302,
      headers: { Location: "https://merchant.example/" },
    }),
  );
  assertEquals(response.status, 302);
  assertEquals(keys.length, 2);
  assertEquals(keys[0].length, 64);
  assertEquals(keys[0].includes("203.0.113.10"), false);
  assertEquals(keys[0] === keys[1], false);
});
