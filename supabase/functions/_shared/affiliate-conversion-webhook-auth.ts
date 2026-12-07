export type AffiliateConversionEnvelope = {
  provider: string;
  timestamp: string;
  eventId: string;
  rawBody: string;
};

const encoder = new TextEncoder();
const MAX_BODY_BYTES = 64 * 1024;

function validEnvelope(input: AffiliateConversionEnvelope): boolean {
  return /^[a-z0-9][a-z0-9_-]{1,39}$/.test(input.provider)
    && /^\d{10}$/.test(input.timestamp)
    && /^[A-Za-z0-9._:-]{1,200}$/.test(input.eventId)
    && encoder.encode(input.rawBody).byteLength <= MAX_BODY_BYTES;
}

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", encoder.encode(value));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function hmacHex(secret: string, canonical: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode(canonical));
  return [...new Uint8Array(signature)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

function constantTimeEqual(left: string, right: string): boolean {
  if (!/^[a-f0-9]{64}$/.test(left) || !/^[a-f0-9]{64}$/.test(right)) return false;
  let mismatch = 0;
  for (let index = 0; index < 64; index += 1) {
    mismatch |= left.charCodeAt(index) ^ right.charCodeAt(index);
  }
  return mismatch === 0;
}

async function canonicalMessage(input: AffiliateConversionEnvelope): Promise<string> {
  const bodyHash = await sha256Hex(input.rawBody);
  return [input.timestamp, input.provider, input.eventId, bodyHash].join("\n");
}

/** Test/staging signer. Production provider adapters must use the provider's documented signing format. */
export async function signAffiliateConversionEnvelope(
  secret: string,
  input: AffiliateConversionEnvelope,
): Promise<string> {
  if (!secret || !validEnvelope(input)) throw new Error("affiliate_conversion_envelope_invalid");
  return hmacHex(secret, await canonicalMessage(input));
}

/**
 * Verifies a normalized server-to-server envelope. This is NOT a universal
 * affiliate-network signature parser; each provider adapter must authenticate
 * its native request before translating it into this canonical envelope.
 */
export async function verifyAffiliateConversionEnvelope(
  secret: string,
  input: AffiliateConversionEnvelope,
  signature: string | null,
  nowSeconds = Math.floor(Date.now() / 1000),
  maxAgeSeconds = 300,
  maxFutureSkewSeconds = 60,
): Promise<boolean> {
  if (!secret || !signature || !validEnvelope(input)) return false;
  const timestamp = Number(input.timestamp);
  if (!Number.isSafeInteger(timestamp) || timestamp > nowSeconds + maxFutureSkewSeconds
    || nowSeconds - timestamp > maxAgeSeconds) return false;
  const expected = await hmacHex(secret, await canonicalMessage(input));
  return constantTimeEqual(expected, signature);
}

/** Stable provider-scoped key; database uniqueness remains the final idempotency guard. */
export function affiliateConversionIdempotencyKey(provider: string, eventId: string): string {
  if (!/^[a-z0-9][a-z0-9_-]{1,39}$/.test(provider)
    || !/^[A-Za-z0-9._:-]{1,200}$/.test(eventId)) {
    throw new Error("affiliate_conversion_event_identity_invalid");
  }
  return `${provider}:${eventId}`;
}
