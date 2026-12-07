export type AdmitadAction = {
  action_id: string | number;
  status: string;
  status_updated: string;
  subid4: string | null;
  action_type: string;
  cart: string | number | null;
  payment: string | number | null;
  currency: string;
  action_date: string;
};

export type MappedAdmitadAction = {
  provider_id: "admitad";
  provider_event_id: string;
  payload_sha256: Uint8Array;
  click_ref: string;
  external_conversion_id: string;
  conversion_type: "lead" | "sale";
  conversion_status: "pending" | "approved" | "rejected";
  amount: number | null;
  currency: string;
  commission_amount: number | null;
  commission_currency: string | null;
  occurred_at: string;
  provider_status: string;
  provider_status_updated: string;
};

export type AdmitadMappingResult =
  | { ok: true; value: MappedAdmitadAction }
  | { ok: false; reason: string };

const SAFE_ID = /^[A-Za-z0-9_-]{8,120}$/;
const MONEY = /^\d{1,12}(\.\d{1,4})?$/;
const ACTION_ID = /^\d{1,30}$/;
const WALL_CLOCK = /^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2}):(\d{2})$/;

function parseMoney(value: string | number | null): number | null | undefined {
  if (value === null) return null;
  const text = String(value);
  if (!MONEY.test(text)) return undefined;
  const parsed = Number(text);
  return Number.isFinite(parsed) && parsed >= 0 ? parsed : undefined;
}

function wallParts(timeZone: string, timestamp: number): number[] | null {
  try {
    const parts = new Intl.DateTimeFormat("en-GB", {
      timeZone,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
      hourCycle: "h23",
    }).formatToParts(new Date(timestamp));
    const get = (type: string) => Number(parts.find((part) => part.type === type)?.value);
    const values = [get("year"), get("month"), get("day"), get("hour"), get("minute"), get("second")];
    return values.every(Number.isFinite) ? values : null;
  } catch {
    return null;
  }
}

function sameParts(a: number[], b: number[]): boolean {
  return a.length === b.length && a.every((value, index) => value === b[index]);
}

/**
 * Admitad report timestamps are documented as wall-clock strings without an
 * explicit UTC offset. Convert only when the account's IANA timezone is known.
 * DST gaps and repeated/ambiguous local times fail closed.
 */
export function parseAdmitadWallClock(value: string, timeZone: string): string | null {
  const match = WALL_CLOCK.exec(value);
  if (!match || !timeZone) return null;
  const target = match.slice(1).map(Number);
  const [year, month, day, hour, minute, second] = target;
  if (month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59 || second > 59) return null;

  const wallUtc = new Date(0);
  wallUtc.setUTCFullYear(year, month - 1, day);
  wallUtc.setUTCHours(hour, minute, second, 0);
  const wallMs = wallUtc.getTime();
  // Reject calendar rollovers such as 31 February.
  if (wallUtc.getUTCFullYear() !== year || wallUtc.getUTCMonth() !== month - 1 || wallUtc.getUTCDate() !== day) return null;

  let candidate = wallMs;
  for (let i = 0; i < 5; i++) {
    const actual = wallParts(timeZone, candidate);
    if (!actual) return null;
    const represented = new Date(0);
    represented.setUTCFullYear(actual[0], actual[1] - 1, actual[2]);
    represented.setUTCHours(actual[3], actual[4], actual[5], 0);
    candidate = wallMs - (represented.getTime() - candidate);
  }
  if (!sameParts(wallParts(timeZone, candidate) ?? [], target)) return null;

  // A repeated local time can map to two UTC instants. Reject rather than guess.
  let matches = 0;
  for (let delta = -3 * 60; delta <= 3 * 60; delta += 15) {
    if (sameParts(wallParts(timeZone, candidate + delta * 60_000) ?? [], target)) matches++;
  }
  if (matches > 1) return null;
  return new Date(candidate).toISOString();
}

function mapStatus(status: string): "pending" | "approved" | "rejected" | null {
  switch (status) {
    case "pending":
    case "approved_but_stalled":
      return "pending";
    case "approved":
    case "confirmed":
    case "confirmed_but_delayed":
      return "approved";
    case "declined":
      return "rejected";
    default:
      return null;
  }
}

async function sha256(value: string): Promise<Uint8Array> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value)));
  return digest;
}

function hex(value: Uint8Array): string {
  return Array.from(value, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export async function mapAdmitadAction(
  action: AdmitadAction,
  timeZone: string,
): Promise<AdmitadMappingResult> {
  const actionId = String(action.action_id);
  if (!ACTION_ID.test(actionId)) return { ok: false, reason: "invalid_action_id" };
  if (typeof action.status_updated !== "string" || !WALL_CLOCK.test(action.status_updated)) {
    return { ok: false, reason: "invalid_status_updated" };
  }
  if (typeof action.subid4 !== "string" || !SAFE_ID.test(action.subid4)) {
    return { ok: false, reason: "missing_or_invalid_subid4_click_ref" };
  }
  if (action.action_type !== "lead" && action.action_type !== "sale") {
    return { ok: false, reason: "unsupported_action_type" };
  }
  const conversionStatus = mapStatus(action.status);
  if (!conversionStatus) return { ok: false, reason: "unknown_provider_status" };
  const currency = typeof action.currency === "string" ? action.currency.toUpperCase() : "";
  if (!/^[A-Z]{3}$/.test(currency)) return { ok: false, reason: "invalid_currency" };

  const amount = parseMoney(action.cart);
  const commissionAmount = parseMoney(action.payment);
  if (amount === undefined) return { ok: false, reason: "invalid_cart_amount" };
  if (commissionAmount === undefined) return { ok: false, reason: "invalid_commission_amount" };
  if (amount === null && action.action_type !== "lead") {
    return { ok: false, reason: "sale_missing_cart_amount" };
  }
  const occurredAt = parseAdmitadWallClock(action.action_date, timeZone);
  if (!occurredAt) return { ok: false, reason: "invalid_or_ambiguous_action_date" };

  const normalized = {
    action_id: actionId,
    status: action.status,
    status_updated: action.status_updated,
    subid4: action.subid4,
    action_type: action.action_type,
    cart: amount,
    payment: commissionAmount,
    currency,
    action_date: action.action_date,
  };
  const canonical = JSON.stringify(normalized);
  const digest = await sha256(canonical);
  const revision = await sha256(action.status_updated);
  return {
    ok: true,
    value: {
      provider_id: "admitad",
      provider_event_id: `admitad-${actionId}-${hex(revision).slice(0, 16)}`,
      payload_sha256: digest,
      click_ref: action.subid4,
      external_conversion_id: actionId,
      conversion_type: action.action_type,
      conversion_status: conversionStatus,
      amount,
      currency,
      commission_amount: commissionAmount,
      commission_currency: commissionAmount === null ? null : currency,
      occurred_at: occurredAt,
      provider_status: action.status,
      provider_status_updated: action.status_updated,
    },
  };
}
