const ALLOWED_ORIGIN = "https://kapay-revenue-os.pages.dev";
const headers = {
  "Access-Control-Allow-Origin": ALLOWED_ORIGIN,
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, content-type",
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
};
const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { ...headers, "Content-Type": "application/json" },
  });
const clip = (v: string | null, n = 160) => v ? v.trim().slice(0, n) : null;
const validAmount = (v: string | null) =>
  v !== null && /^\d{1,12}(\.\d{1,4})?$/.test(v) && Number.isFinite(Number(v));

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    const origin = req.headers.get("origin");
    if (origin && origin !== ALLOWED_ORIGIN) return new Response(null, { status: 403, headers });
    return new Response(null, { status: 204, headers });
  }
  if (req.method !== "GET") return json({ error: "method_not_allowed" }, 405);

  const url = new URL(req.url);
  const supplied = req.headers.get("authorization")?.replace(/^Bearer\s+/i, "")
    || url.searchParams.get("token") || "";
  const expected = Deno.env.get("AFFILIATE_POSTBACK_TOKEN") || "";
  if (!expected || supplied.length !== expected.length) return json({ error: "unauthorized" }, 401);
  let diff = 0;
  for (let i = 0; i < expected.length; i++) diff |= expected.charCodeAt(i) ^ supplied.charCodeAt(i);
  if (diff !== 0) return json({ error: "unauthorized" }, 401);

  const p = url.searchParams;
  const clickRef = clip(p.get("click_ref"), 80);
  const externalId = clip(p.get("conversion_id"), 180);
  const source = clip(p.get("source"), 80);
  const type = p.get("type") || "sale";
  const status = p.get("status") || "pending";
  const amountRaw = p.get("amount");
  const commissionRaw = p.get("commission");
  const currency = (p.get("currency") || "").toUpperCase();
  const commissionCurrency = (p.get("commission_currency") || currency).toUpperCase();

  if (!clickRef || !externalId || !source || !/^[A-Za-z0-9_.-]{2,80}$/.test(source)) {
    return json({ error: "missing_or_invalid_identifiers" }, 400);
  }
  if (!["lead", "sale", "trial", "subscription", "other"].includes(type)) return json({ error: "invalid_type" }, 400);
  if (!["pending", "approved", "rejected", "refunded"].includes(status)) return json({ error: "invalid_status" }, 400);
  if (amountRaw !== null && !validAmount(amountRaw)) return json({ error: "invalid_amount" }, 400);
  if (commissionRaw !== null && !validAmount(commissionRaw)) return json({ error: "invalid_commission" }, 400);
  if (currency && !/^[A-Z]{3}$/.test(currency)) return json({ error: "invalid_currency" }, 400);
  if (commissionCurrency && !/^[A-Z]{3}$/.test(commissionCurrency)) return json({ error: "invalid_commission_currency" }, 400);

  const projectUrl = Deno.env.get("SUPABASE_URL");
  const secretMapRaw = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (!projectUrl || !secretMapRaw) return json({ error: "postback_unavailable" }, 503);
  let secretKey = "";
  try { secretKey = JSON.parse(secretMapRaw).default || ""; } catch { /* no secret */ }
  if (!secretKey) return json({ error: "postback_unavailable" }, 503);
  const apiHeaders = { apikey: secretKey, "Content-Type": "application/json" };

  try {
    const clickQuery = new URLSearchParams({
      click_ref: `eq.${clickRef}`,
      select: "id,direction_id,campaign_id,offer_id",
      limit: "1",
    });
    const clickResponse = await fetch(`${projectUrl}/rest/v1/affiliate_clicks?${clickQuery}`, { headers: apiHeaders });
    if (!clickResponse.ok) return json({ error: "click_lookup_failed" }, 503);
    const clicks = await clickResponse.json();
    const click = clicks[0];
    if (!click) return json({ error: "unknown_click_ref" }, 404);

    const conversion: Record<string, unknown> = {
      direction_id: click.direction_id,
      campaign_id: click.campaign_id,
      offer_id: click.offer_id,
      click_id: click.id,
      external_conversion_id: externalId,
      conversion_type: type,
      status,
      source,
    };
    const occurredAt = clip(p.get("occurred_at"), 40);
    if (occurredAt) {
      const parsedDate = new Date(occurredAt);
      if (!Number.isFinite(parsedDate.getTime())) return json({ error: "invalid_occurred_at" }, 400);
      conversion.occurred_at = parsedDate.toISOString();
    }
    if (amountRaw !== null) conversion.amount = Number(amountRaw);
    if (currency) conversion.currency = currency;
    const notes = clip(p.get("notes"), 500);
    if (notes) conversion.notes = notes;

    const conversionUrl = new URL(`${projectUrl}/rest/v1/affiliate_conversions`);
    conversionUrl.searchParams.set("on_conflict", "source,external_conversion_id");
    const inserted = await fetch(conversionUrl, {
      method: "POST",
      headers: { ...apiHeaders, Prefer: "resolution=merge-duplicates,return=representation" },
      body: JSON.stringify(conversion),
    });
    if (!inserted.ok) return json({ error: "conversion_save_failed" }, 503);
    const insertedRows = await inserted.json();
    const conversionId = insertedRows[0]?.id;
    if (!conversionId) return json({ error: "conversion_idempotency_failed" }, 503);

    const commissionStatus = status === "approved"
      ? "approved"
      : status === "rejected" ? "rejected"
      : status === "refunded" ? "reversed" : "pending";

    if (commissionRaw !== null) {
      const commissionUrl = new URL(`${projectUrl}/rest/v1/affiliate_commissions`);
      commissionUrl.searchParams.set("on_conflict", "conversion_id");
      const commissionResponse = await fetch(commissionUrl, {
        method: "POST",
        headers: { ...apiHeaders, Prefer: "resolution=merge-duplicates,return=minimal" },
        body: JSON.stringify({
          direction_id: click.direction_id,
          conversion_id: conversionId,
          offer_id: click.offer_id,
          amount: Number(commissionRaw),
          currency: commissionCurrency || "USD",
          status: commissionStatus,
          external_ref: externalId,
          notes: "Created or updated by authenticated affiliate postback",
        }),
      });
      if (!commissionResponse.ok) return json({ error: "commission_save_failed" }, 503);
    } else {
      const commissionUrl = new URL(`${projectUrl}/rest/v1/affiliate_commissions`);
      commissionUrl.searchParams.set("conversion_id", `eq.${conversionId}`);
      const commissionUpdate = await fetch(commissionUrl, {
        method: "PATCH",
        headers: { ...apiHeaders, Prefer: "return=minimal" },
        body: JSON.stringify({ status: commissionStatus }),
      });
      if (!commissionUpdate.ok) return json({ error: "commission_status_update_failed" }, 503);
    }
    return json({ ok: true, conversion_id: conversionId, duplicate_safe: true });
  } catch {
    return json({ error: "postback_processing_failed" }, 503);
  }
});
