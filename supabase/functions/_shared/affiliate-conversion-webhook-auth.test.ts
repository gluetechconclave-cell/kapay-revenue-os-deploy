import {
  affiliateConversionIdempotencyKey,
  signAffiliateConversionEnvelope,
  verifyAffiliateConversionEnvelope,
} from "./affiliate-conversion-webhook-auth.ts";

const secret = "test-only-conversion-secret-never-use-in-production";
const envelope = {
  provider: "demo_network",
  timestamp: "1796688000",
  eventId: "event-0001",
  rawBody: '{"click_ref":"opaque-click","status":"approved","amount":12.5}',
};

Deno.test("conversion envelope accepts valid HMAC inside the replay window", async () => {
  const signature = await signAffiliateConversionEnvelope(secret, envelope);
  const accepted = await verifyAffiliateConversionEnvelope(secret, envelope, signature, 1796688120);
  if (!accepted) throw new Error("valid conversion envelope was rejected");
});

Deno.test("conversion envelope rejects altered body, identity, secret and signature", async () => {
  const signature = await signAffiliateConversionEnvelope(secret, envelope);
  const alteredBody = { ...envelope, rawBody: '{"click_ref":"other"}' };
  const alteredEvent = { ...envelope, eventId: "event-0002" };
  if (await verifyAffiliateConversionEnvelope(secret, alteredBody, signature, 1796688120)) {
    throw new Error("body tampering was accepted");
  }
  if (await verifyAffiliateConversionEnvelope(secret, alteredEvent, signature, 1796688120)) {
    throw new Error("event identity tampering was accepted");
  }
  if (await verifyAffiliateConversionEnvelope("wrong-secret", envelope, signature, 1796688120)) {
    throw new Error("wrong secret was accepted");
  }
  if (await verifyAffiliateConversionEnvelope(secret, envelope, "bad-signature", 1796688120)) {
    throw new Error("malformed signature was accepted");
  }
});

Deno.test("conversion envelope rejects stale and excessively future timestamps", async () => {
  const signature = await signAffiliateConversionEnvelope(secret, envelope);
  if (await verifyAffiliateConversionEnvelope(secret, envelope, signature, 1796688361)) {
    throw new Error("stale event was accepted");
  }
  if (await verifyAffiliateConversionEnvelope(secret, envelope, signature, 1796687900)) {
    throw new Error("future timestamp outside skew was accepted");
  }
});

Deno.test("conversion envelope rejects malformed identity and oversized body", async () => {
  const signature = await signAffiliateConversionEnvelope(secret, envelope);
  if (await verifyAffiliateConversionEnvelope(secret, { ...envelope, provider: "../bad" }, signature, 1796688120)) {
    throw new Error("invalid provider identifier was accepted");
  }
  if (await verifyAffiliateConversionEnvelope(secret, { ...envelope, rawBody: "x".repeat(65537) }, signature, 1796688120)) {
    throw new Error("oversized body was accepted");
  }
});

Deno.test("idempotency identity is namespaced by provider and event ID", () => {
  const key = affiliateConversionIdempotencyKey("demo_network", "event-0001");
  if (key !== "demo_network:event-0001") throw new Error("unexpected idempotency key");
  if (key === affiliateConversionIdempotencyKey("other_network", "event-0001")) {
    throw new Error("provider namespace was not included");
  }
});
