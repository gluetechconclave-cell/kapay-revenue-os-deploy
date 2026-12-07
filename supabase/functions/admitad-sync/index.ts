import {
  mapAdmitadAction,
  type AdmitadAction,
} from "../_shared/admitad-action-mapper.ts";

type JsonObject = Record<string, unknown>;
type RpcEvent = {
  provider_id: "admitad";
  provider_event_id: string;
  payload_sha256: string;
  click_ref: string;
  external_conversion_id: string;
  conversion_type: "lead" | "sale";
  conversion_status: "pending" | "approved" | "rejected";
  amount: number | null;
  currency: string;
  commission_amount: number | null;
  commission_currency: string | null;
  occurred_at: string;
};

const API_ROOT = "https://api.admitad.com";
const PAGE_SIZE = 100;
const DEFAULT_MAX_PAGES = 50;
const DEFAULT_INITIAL_LOOKBACK_HOURS = 48;
const DEFAULT_OVERLAP_MINUTES = 10;

class SyncError extends Error {
  constructor(readonly code: string) {
    super(code);
  }
}

const json = (body: JsonObject, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
    },
  });

function constantTimeEqual(actual: string, expected: string): boolean {
  if (!actual || !expected || actual.length !== expected.length) return false;
  let mismatch = 0;
  for (let i = 0; i < expected.length; i++) {
    mismatch |= actual.charCodeAt(i) ^ expected.charCodeAt(i);
  }
  return mismatch === 0;
}

function integerEnv(name: string, fallback: number, min: number, max: number): number {
  const raw = Deno.env.get(name);
  if (!raw) return fallback;
  const value = Number(raw);
  return Number.isInteger(value) ? Math.max(min, Math.min(max, value)) : fallback;
}

function formatAdmitadWallClock(date: Date, timeZone: string): string {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone,
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hourCycle: "h23",
  }).formatToParts(date);
  const part = (type: string) => parts.find((item) => item.type === type)?.value;
  const day = part("day");
  const month = part("month");
  const year = part("year");
  const hour = part("hour");
  const minute = part("minute");
  const second = part("second");
  if (!day || !month || !year || !hour || !minute || !second) {
    throw new SyncError("timezone_format_failed");
  }
  return `${day}.${month}.${year} ${hour}:${minute}:${second}`;
}

async function sha256Hex(value: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value)));
  return Array.from(digest, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function safeAction(action: JsonObject): AdmitadAction {
  return {
    action_id: action.action_id as string | number,
    status: String(action.status ?? ""),
    status_updated: String(action.status_updated ?? ""),
    subid4: typeof action.subid4 === "string" ? action.subid4 : null,
    action_type: String(action.action_type ?? ""),
    cart: typeof action.cart === "string" || typeof action.cart === "number" ? action.cart : null,
    payment: typeof action.payment === "string" || typeof action.payment === "number" ? action.payment : null,
    currency: String(action.currency ?? ""),
    action_date: String(action.action_date ?? ""),
  };
}

async function issueFor(action: JsonObject, reason: string) {
  const normalized = safeAction(action);
  const actionId = /^\d{1,30}$/.test(String(normalized.action_id)) ? String(normalized.action_id) : "unknown";
  const revisionSeed = /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(normalized.status_updated)
    ? normalized.status_updated
    : JSON.stringify(normalized);
  const revisionHash = await sha256Hex(revisionSeed);
  const digest = await sha256Hex(JSON.stringify(normalized));
  return {
    provider_id: "admitad",
    provider_event_id: `admitad-${actionId}-${revisionHash.slice(0, 16)}`,
    external_conversion_id: actionId === "unknown" ? null : actionId,
    reason_code: /^[a-z0-9_]{1,64}$/.test(reason) ? reason : "mapping_rejected",
    payload_sha256: digest,
  };
}

function getSupabaseServiceKey(): string {
  const direct = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (direct) return direct;
  const secretMap = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (!secretMap) return "";
  try {
    const parsed = JSON.parse(secretMap);
    return typeof parsed.default === "string" ? parsed.default : "";
  } catch {
    return "";
  }
}

async function rpc<T>(baseUrl: string, serviceKey: string, name: string, body: JsonObject): Promise<T> {
  const response = await fetch(`${baseUrl}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
      "Content-Type": "application/json",
      Accept: "application/json",
    },
    body: JSON.stringify(body),
  });
  if (!response.ok) throw new SyncError("database_rpc_failed");
  const responseText = await response.text();
  return (responseText ? JSON.parse(responseText) : undefined) as T;
}

async function getAccessToken(clientId: string, clientSecret: string): Promise<string> {
  const response = await fetch(`${API_ROOT}/token/`, {
    method: "POST",
    headers: {
      Authorization: `Basic ${btoa(`${clientId}:${clientSecret}`)}`,
      "Content-Type": "application/x-www-form-urlencoded",
      Accept: "application/json",
    },
    body: new URLSearchParams({ grant_type: "client_credentials", scope: "statistics", client_id: clientId }),
  });
  if (response.status === 401 || response.status === 403) throw new SyncError("provider_auth_failed");
  if (response.status === 429) throw new SyncError("provider_rate_limited");
  if (!response.ok) throw new SyncError("provider_token_unavailable");
  const data = await response.json() as { access_token?: string };
  if (!data.access_token) throw new SyncError("provider_token_invalid");
  return data.access_token;
}

async function fetchActionPage(
  accessToken: string,
  start: string,
  end: string,
  offset: number,
): Promise<{ results: JsonObject[]; total: number }> {
  const url = new URL(`${API_ROOT}/statistics/actions/`);
  url.searchParams.set("status_updated_start", start);
  url.searchParams.set("status_updated_end", end);
  url.searchParams.set("offset", String(offset));
  url.searchParams.set("limit", String(PAGE_SIZE));
  url.searchParams.set("total", "0");
  const response = await fetch(url, {
    headers: { Authorization: `Bearer ${accessToken}`, Accept: "application/json" },
  });
  if (response.status === 401 || response.status === 403) throw new SyncError("provider_auth_failed");
  if (response.status === 429) throw new SyncError("provider_rate_limited");
  if (!response.ok) throw new SyncError("provider_report_unavailable");
  const data = await response.json() as {
    results?: unknown;
    _meta?: { count?: number; total_count?: number; limit?: number; offset?: number };
  };
  if (!Array.isArray(data.results) || !data.results.every((item) => !!item && typeof item === "object")) {
    throw new SyncError("provider_report_invalid");
  }
  const results = data.results as JsonObject[];
  const reportedTotal = data._meta?.count ?? data._meta?.total_count;
  if (reportedTotal === undefined && results.length === PAGE_SIZE) {
    throw new SyncError("provider_report_pagination_metadata_missing");
  }
  const total = Number(reportedTotal ?? results.length);
  if (!Number.isFinite(total) || total < 0) throw new SyncError("provider_report_invalid");
  return { results, total };
}

async function runSync(request: Request): Promise<Response> {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  if (Deno.env.get("ADMITAD_SYNC_ENABLED") !== "true") {
    return json({ error: "provider_sync_disabled" }, 503);
  }

  const syncToken = Deno.env.get("ADMITAD_SYNC_TOKEN") || "";
  const supplied = request.headers.get("x-kapay-sync-token") || "";
  if (!constantTimeEqual(supplied, syncToken)) return json({ error: "unauthorized" }, 401);

  const clientId = Deno.env.get("ADMITAD_CLIENT_ID") || "";
  const clientSecret = Deno.env.get("ADMITAD_CLIENT_SECRET") || "";
  const timeZone = Deno.env.get("ADMITAD_TIME_ZONE") || "";
  const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
  const serviceKey = getSupabaseServiceKey();
  if (!clientId || !clientSecret || !timeZone || !supabaseUrl || !serviceKey) {
    return json({ error: "provider_sync_configuration_incomplete" }, 503);
  }

  const now = new Date();
  const maxPages = integerEnv("ADMITAD_MAX_PAGES", DEFAULT_MAX_PAGES, 1, 200);
  const overlapMinutes = integerEnv("ADMITAD_OVERLAP_MINUTES", DEFAULT_OVERLAP_MINUTES, 1, 60);
  const initialLookbackHours = integerEnv(
    "ADMITAD_INITIAL_LOOKBACK_HOURS",
    DEFAULT_INITIAL_LOOKBACK_HOURS,
    1,
    24 * 30,
  );

  try {
    // Validate the IANA timezone before requesting the provider API.
    const windowEnd = formatAdmitadWallClock(now, timeZone);
    const stateRows = await rpc<Array<{ cursor_at: string | null }>>(
      supabaseUrl,
      serviceKey,
      "get_affiliate_provider_sync_state",
      { p_provider_id: "admitad" },
    );
    const cursor = stateRows[0]?.cursor_at ? new Date(stateRows[0].cursor_at) : null;
    if (cursor && !Number.isFinite(cursor.getTime())) throw new SyncError("sync_cursor_invalid");
    const windowStartDate = cursor
      ? new Date(cursor.getTime() - overlapMinutes * 60_000)
      : new Date(now.getTime() - initialLookbackHours * 60 * 60_000);
    const windowStart = formatAdmitadWallClock(windowStartDate, timeZone);

    const accessToken = await getAccessToken(clientId, clientSecret);
    let offset = 0;
    let total = 0;
    let pages = 0;
    let fetched = 0;
    let accepted = 0;
    let duplicates = 0;
    let quarantined = 0;

    while (pages < maxPages) {
      const page = await fetchActionPage(accessToken, windowStart, windowEnd, offset);
      total = page.total;
      if (page.results.length === 0) break;
      pages++;
      fetched += page.results.length;

      const validEvents: RpcEvent[] = [];
      const issues: Awaited<ReturnType<typeof issueFor>>[] = [];
      for (const raw of page.results) {
        const mapped = await mapAdmitadAction(safeAction(raw), timeZone);
        if (!mapped.ok) {
          issues.push(await issueFor(raw, mapped.reason));
          continue;
        }
        const value = mapped.value;
        validEvents.push({
          provider_id: "admitad",
          provider_event_id: value.provider_event_id,
          payload_sha256: Array.from(value.payload_sha256, (byte) => byte.toString(16).padStart(2, "0")).join(""),
          click_ref: value.click_ref,
          external_conversion_id: value.external_conversion_id,
          conversion_type: value.conversion_type,
          conversion_status: value.conversion_status,
          amount: value.amount,
          currency: value.currency,
          commission_amount: value.commission_amount,
          commission_currency: value.commission_currency,
          occurred_at: value.occurred_at,
        });
      }

      const mappingIssueCount = issues.length;
      if (validEvents.length > 0) {
        const results = await rpc<Array<{ outcome: string; conversion_id: string | null; error_code: string | null }>>(
          supabaseUrl,
          serviceKey,
          "ingest_affiliate_conversion_batch_v2",
          { p_events: validEvents },
        );
        if (!Array.isArray(results) || results.length !== validEvents.length) {
          throw new SyncError("database_batch_response_invalid");
        }
        for (let i = 0; i < results.length; i++) {
          const result = results[i];
          if (result.outcome === "accepted") accepted++;
          else if (result.outcome === "duplicate") duplicates++;
          else {
            quarantined++;
            const source = validEvents[i];
            issues.push({
              provider_id: "admitad",
              provider_event_id: source.provider_event_id,
              external_conversion_id: source.external_conversion_id,
              reason_code: result.outcome === "conflict"
                ? "event_digest_conflict"
                : (result.error_code && /^[a-z0-9_]{1,64}$/.test(result.error_code)
                  ? result.error_code
                  : "provider_event_rejected"),
              payload_sha256: source.payload_sha256,
            });
          }
        }
      }

      if (issues.length > 0) {
        const recorded = await rpc<number>(
          supabaseUrl,
          serviceKey,
          "record_affiliate_provider_sync_issues_batch",
          { p_issues: issues },
        );
        if (recorded !== issues.length) throw new SyncError("issue_ledger_write_failed");
        quarantined += mappingIssueCount;
      }

      offset += page.results.length;
      if (offset >= total || page.results.length < PAGE_SIZE) break;
    }

    if (offset < total && pages >= maxPages) throw new SyncError("provider_page_limit_exceeded");

    await rpc<string>(
      supabaseUrl,
      serviceKey,
      "commit_affiliate_provider_sync_state",
      { p_provider_id: "admitad", p_cursor_at: now.toISOString() },
    );

    return json({
      ok: true,
      provider: "admitad",
      window_start: windowStart,
      window_end: windowEnd,
      pages,
      fetched,
      accepted,
      duplicates,
      quarantined,
      cursor_committed: true,
    });
  } catch (error) {
    const code = error instanceof SyncError ? error.code : "sync_failed";
    try {
      await rpc<void>(supabaseUrl, serviceKey, "record_affiliate_provider_sync_failure", {
        p_provider_id: "admitad",
        p_error_code: code,
      });
    } catch {
      // Preserve the original failure; never log provider payloads or credentials.
    }
    return json({ error: code, cursor_committed: false }, 503);
  }
}

Deno.serve(runSync);
