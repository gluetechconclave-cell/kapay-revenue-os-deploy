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
  let capturedUrl: URL | null = null;
  let capturedInit: RequestInit | null = null;
  const response = await handleAffiliateClickIngress(
    request(),
    env(),
    async (input, init) => {
      capturedUrl = new URL(String(input));
      capturedInit = init || null;
      return new Response(null, {
        status: 302,
        headers: { Location: "https://merchant.example/item?sub_id=opaque-click-ref" },
      });
    },
  );
  assertEquals(response.status, 302);
  assertEquals(response.headers.get("location"), "https://merchant.example/item?sub_id=opaque-click-ref");
  assertEquals(capturedUrl?.origin, "https://oliyosohbvroweyywzhf.supabase.co");
  assertEquals(capturedUrl?.pathname, "/functions/v1/affiliate-click");
  assertEquals(capturedUrl?.searchParams.get("tid"), "0123456789abcdef");
  const forwarded = new Headers(capturedInit?.headers);
  assertEquals(forwarded.get("x-kapay-ingress-token"), "test-only-ingress-token");
  assertEquals(forwarded.get("user-agent"), "test-agent");
  assertEquals(forwarded.get("referer"), "https://publisher.example/story?secret=discarded");
  assertEquals(forwarded.get("authorization"), null);
  assertEquals(forwarded.get("x-forwarded-for"), null);
  assertEquals(capturedInit?.redirect, "manual");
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
