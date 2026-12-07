import {
  signAffiliateGatewayRequest,
  verifyAffiliateGatewayRequest,
} from "./affiliate-gateway-auth.ts";

Deno.test("gateway HMAC accepts a valid request within the timestamp window", async () => {
  const timestamp = "1796688000";
  const signature = await signAffiliateGatewayRequest(
    "test-only-secret-never-use-in-production",
    timestamp,
    "tracking-link-123",
  );
  const valid = await verifyAffiliateGatewayRequest(
    "test-only-secret-never-use-in-production",
    timestamp,
    "tracking-link-123",
    signature,
    1796688030,
  );
  if (!valid) throw new Error("valid gateway signature was rejected");
  const boundaryValid = await verifyAffiliateGatewayRequest("test-only-secret-never-use-in-production", timestamp, "tracking-link-123", signature, 1796688060);
  if (!boundaryValid) throw new Error("60-second boundary should be accepted");
});

Deno.test("gateway HMAC rejects tampering, wrong secret and stale timestamps", async () => {
  const timestamp = "1796688000";
  const secret = "test-only-secret-never-use-in-production";
  const signature = await signAffiliateGatewayRequest(secret, timestamp, "tracking-link-123");

  if (await verifyAffiliateGatewayRequest(secret, timestamp, "tracking-link-999", signature, 1796688030)) {
    throw new Error("signature must bind the tracking ID");
  }
  if (await verifyAffiliateGatewayRequest("wrong-secret", timestamp, "tracking-link-123", signature, 1796688030)) {
    throw new Error("signature must reject a wrong secret");
  }
  if (await verifyAffiliateGatewayRequest(secret, timestamp, "tracking-link-123", signature, 1796688120)) {
    throw new Error("stale signature must be rejected");
  }
  if (await verifyAffiliateGatewayRequest(secret, timestamp, "tracking-link-123", "invalid", 1796688030)) {
    throw new Error("malformed signature must be rejected");
  }
});
