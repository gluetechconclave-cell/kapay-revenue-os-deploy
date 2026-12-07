const encoder = new TextEncoder();

function toHex(bytes: ArrayBuffer): string {
  return Array.from(new Uint8Array(bytes), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export async function signAffiliateGatewayRequest(
  secret: string,
  timestamp: string,
  trackingId: string,
): Promise<string> {
  if (!secret || !/^\d{10}$/.test(timestamp) || !/^[A-Za-z0-9_-]{8,80}$/.test(trackingId)) {
    throw new Error("invalid_gateway_signature_input");
  }
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "HMAC",
    key,
    encoder.encode(`${timestamp}\nGET\n${trackingId}`),
  );
  return toHex(signature);
}

export async function verifyAffiliateGatewayRequest(
  secret: string,
  timestamp: string | null,
  trackingId: string,
  signature: string | null,
  nowSeconds = Math.floor(Date.now() / 1000),
): Promise<boolean> {
  if (!timestamp || !signature || !/^\d{10}$/.test(timestamp)) return false;
  const issuedAt = Number(timestamp);
  if (!Number.isSafeInteger(issuedAt) || Math.abs(nowSeconds - issuedAt) > 60) return false;
  if (!/^[a-f0-9]{64}$/.test(signature)) return false;

  const expected = await signAffiliateGatewayRequest(secret, timestamp, trackingId);
  const a = encoder.encode(expected);
  const b = encoder.encode(signature);
  if (a.length !== b.length) return false;
  let difference = 0;
  for (let i = 0; i < a.length; i++) difference |= a[i] ^ b[i];
  return difference === 0;
}
