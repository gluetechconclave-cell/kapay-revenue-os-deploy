export type AffiliateProvider =
  | "awin"
  | "cj_affiliate"
  | "firstpromoter"
  | "impact"
  | "partnerstack"
  | "rakuten_advertising"
  | "rewardful";

export type ProviderVerificationSupport =
  | { provider: "rewardful"; supported: true; scheme: "hmac-sha256-raw-body" }
  | { provider: Exclude<AffiliateProvider, "rewardful">; supported: false; reason: "official-signature-contract-not-verified" };

export const PROVIDER_VERIFICATION_SUPPORT: Record<AffiliateProvider, ProviderVerificationSupport> = {
  awin: { provider: "awin", supported: false, reason: "official-signature-contract-not-verified" },
  cj_affiliate: { provider: "cj_affiliate", supported: false, reason: "official-signature-contract-not-verified" },
  firstpromoter: { provider: "firstpromoter", supported: false, reason: "official-signature-contract-not-verified" },
  impact: { provider: "impact", supported: false, reason: "official-signature-contract-not-verified" },
  partnerstack: { provider: "partnerstack", supported: false, reason: "official-signature-contract-not-verified" },
  rakuten_advertising: { provider: "rakuten_advertising", supported: false, reason: "official-signature-contract-not-verified" },
  rewardful: { provider: "rewardful", supported: true, scheme: "hmac-sha256-raw-body" },
};

function toHex(bytes: Uint8Array): string {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function constantTimeHexEqual(actual: string, expected: string): boolean {
  if (!/^[a-f0-9]{64}$/i.test(actual) || !/^[a-f0-9]{64}$/i.test(expected)) return false;
  const normalizedActual = actual.toLowerCase();
  const normalizedExpected = expected.toLowerCase();
  let mismatch = 0;
  for (let i = 0; i < 64; i++) {
    mismatch |= normalizedActual.charCodeAt(i) ^ normalizedExpected.charCodeAt(i);
  }
  return mismatch === 0;
}

/** Verify HMAC-SHA256(secret, exact raw body), hex encoded in X-Rewardful-Signature. */
export async function verifyRewardfulSignature(
  rawBody: Uint8Array | string,
  signatureHeader: string | null,
  signingSecret: string | null | undefined,
): Promise<boolean> {
  if (!signatureHeader || !signingSecret) return false;
  const signature = signatureHeader.trim();
  if (!/^[a-f0-9]{64}$/i.test(signature)) return false;

  const body = typeof rawBody === "string" ? new TextEncoder().encode(rawBody) : rawBody;
  if (body.byteLength === 0 || body.byteLength > 256 * 1024) return false;

  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(signingSecret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const bodyBuffer = new ArrayBuffer(body.byteLength);
  new Uint8Array(bodyBuffer).set(body);
  const digest = new Uint8Array(await crypto.subtle.sign("HMAC", key, bodyBuffer));
  return constantTimeHexEqual(signature, toHex(digest));
}

/** Candidate key only; durable replay protection requires a database UNIQUE constraint. */
export function buildProviderEventKey(provider: AffiliateProvider, eventId: string): string | null {
  if (!/^[A-Za-z0-9_-]{1,180}$/.test(eventId)) return null;
  return `${provider}:${eventId}`;
}
