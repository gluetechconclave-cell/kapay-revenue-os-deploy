export type ClickMetadata = {
  country_code: string | null;
  device_type: "mobile" | "tablet" | "desktop" | "unknown";
  referrer_host: string | null;
  landing_path: string | null;
};

const CLICK_ID_PARAMETER = /^[A-Za-z0-9_.-]{1,40}$/;
const TRACKING_ID = /^[A-Za-z0-9_-]{8,64}$/;

export function parseTrackingId(url: URL): string | null {
  const value = url.searchParams.get("tid");
  return value && TRACKING_ID.test(value) ? value : null;
}

export function isValidClickIdParameter(value: string | null): value is string {
  return value !== null && CLICK_ID_PARAMETER.test(value);
}

export function buildSafeRedirectUrl(
  destination: string,
  clickIdParameter: string | null,
  clickRef: string,
): URL {
  let url: URL;
  try {
    url = new URL(destination);
  } catch {
    throw new Error("affiliate_click_destination_invalid");
  }
  const host = url.hostname.toLowerCase();
  const ipv4 = host.split(".").map((part) => /^\d+$/.test(part) ? Number(part) : NaN);
  const isIpv4 = ipv4.length === 4 && ipv4.every((part) => Number.isInteger(part) && part >= 0 && part <= 255);
  const isPrivateIpv4 = isIpv4 && (
    ipv4[0] === 0 || ipv4[0] === 10 || ipv4[0] === 127 ||
    (ipv4[0] === 169 && ipv4[1] === 254) ||
    (ipv4[0] === 172 && ipv4[1] >= 16 && ipv4[1] <= 31) ||
    (ipv4[0] === 192 && ipv4[1] === 168) ||
    ipv4[0] >= 224
  );
  if (
    url.protocol !== "https:" ||
    !host ||
    url.username ||
    url.password ||
    host === "localhost" ||
    host.endsWith(".localhost") ||
    host.endsWith(".local") ||
    host.startsWith("[") ||
    isPrivateIpv4
  ) {
    throw new Error("affiliate_click_destination_unsafe");
  }
  if (clickIdParameter !== null) {
    if (!isValidClickIdParameter(clickIdParameter)) {
      throw new Error("affiliate_click_id_parameter_invalid");
    }
    // Admitad standard network links support SubID4 as a query parameter.
    // Direct advertiser URLs use a different embedded format and are rejected
    // until a program-specific adapter is explicitly configured.
    if (clickIdParameter === "subid4") {
      if (host !== "ad.admitad.com" || !/^\\/(?:g|goto)\\//.test(url.pathname)) {
        throw new Error("affiliate_admitad_standard_link_required");
      }
      if (!/^[A-Za-z0-9_-]{8,120}$/.test(clickRef)) {
        throw new Error("affiliate_admitad_subid4_invalid");
      }
    }
    if (["admitad_uid", "dp"].includes(clickIdParameter)) {
      throw new Error("affiliate_admitad_direct_link_format_unsupported");
    }
    url.searchParams.set(clickIdParameter, clickRef);
  }
  return url;
}

function safeHost(value: string | null): string | null {
  if (!value || value.length > 2048) return null;
  try {
    const url = new URL(value);
    if (!["http:", "https:"].includes(url.protocol)) return null;
    const host = url.hostname.toLowerCase();
    if (!host || host === "localhost" || host.endsWith(".localhost")) return null;
    return host.slice(0, 253);
  } catch {
    return null;
  }
}

function safePath(value: string | null): string | null {
  if (!value || value.length > 2048) return null;
  try {
    const path = new URL(value).pathname;
    if (
      path.length > 180 ||
      /@|%40|[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/i.test(path) ||
      /(?:^|\/)[0-9]{6,}(?:\/|$)/.test(path) ||
      /[0-9a-f]{8}-[0-9a-f-]{27,}/i.test(path)
    ) return null;
    return path === "/" ? "/" : path.slice(0, 180);
  } catch {
    return null;
  }
}

export function normalizeClickMetadata(
  userAgent: string | null,
  referrer: string | null,
): ClickMetadata {
  const ua = (userAgent || "").slice(0, 512).toLowerCase();
  let device_type: ClickMetadata["device_type"] = "unknown";
  if (/ipad|tablet|kindle|silk/.test(ua)) device_type = "tablet";
  else if (/mobile|iphone|ipod|android/.test(ua)) device_type = "mobile";
  else if (ua) device_type = "desktop";

  return {
    // Country is deliberately not inferred from an untrusted forwarded header.
    country_code: null,
    device_type,
    referrer_host: safeHost(referrer),
    landing_path: safePath(referrer),
  };
}

export function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let mismatch = 0;
  for (let i = 0; i < a.length; i++) mismatch |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return mismatch === 0;
}
