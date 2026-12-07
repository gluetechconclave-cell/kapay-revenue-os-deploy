import { assertEquals } from "jsr:@std/assert";
import {
  buildProviderEventKey,
  PROVIDER_VERIFICATION_SUPPORT,
  verifyRewardfulSignature,
} from "../_shared/affiliate-postback-verification.ts";

async function sign(body: string, secret: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const digest = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(body)));
  return Array.from(digest, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

Deno.test("Rewardful accepts exact raw body with valid HMAC-SHA256", async () => {
  const body = '{ "event": {"id":"evt_123"}, "request": {"id":"req_456"} }';
  const signature = await sign(body, "test-signing-secret");
  assertEquals(await verifyRewardfulSignature(body, signature, "test-signing-secret"), true);
});

Deno.test("Rewardful rejects changed body, wrong secret and missing signature", async () => {
  const body = '{"event":{"id":"evt_123"}}';
  const signature = await sign(body, "test-signing-secret");
  assertEquals(await verifyRewardfulSignature(body + " ", signature, "test-signing-secret"), false);
  assertEquals(await verifyRewardfulSignature(body, signature, "wrong-secret"), false);
  assertEquals(await verifyRewardfulSignature(body, null, "test-signing-secret"), false);
  assertEquals(await verifyRewardfulSignature(body, signature, null), false);
});

Deno.test("Rewardful rejects malformed, empty and oversized payloads", async () => {
  assertEquals(await verifyRewardfulSignature("body", "not-a-signature", "secret"), false);
  assertEquals(await verifyRewardfulSignature("", "a".repeat(64), "secret"), false);
  assertEquals(await verifyRewardfulSignature("x".repeat(256 * 1024 + 1), "a".repeat(64), "secret"), false);
});

Deno.test("provider registry enables only the documented Rewardful verifier", () => {
  assertEquals(PROVIDER_VERIFICATION_SUPPORT.rewardful.supported, true);
  for (const provider of ["awin", "cj_affiliate", "firstpromoter", "impact", "partnerstack", "rakuten_advertising"] as const) {
    assertEquals(PROVIDER_VERIFICATION_SUPPORT[provider].supported, false);
  }
});

Deno.test("provider event keys are namespaced and reject unsafe identifiers", () => {
  assertEquals(buildProviderEventKey("rewardful", "evt_123"), "rewardful:evt_123");
  assertEquals(buildProviderEventKey("partnerstack", "evt-456"), "partnerstack:evt-456");
  assertEquals(buildProviderEventKey("rewardful", "bad:event"), null);
  assertEquals(buildProviderEventKey("rewardful", "x".repeat(181)), null);
});
