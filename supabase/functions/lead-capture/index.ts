import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const ALLOWED_ORIGIN = "https://kapay-revenue-os.pages.dev";
const cors = {
  "Access-Control-Allow-Origin": ALLOWED_ORIGIN,
  "Access-Control-Allow-Headers": "content-type, apikey",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
};
const reply = (data: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
const clean = (v: unknown, n: number) => typeof v === "string" ? v.trim().slice(0, n) : "";
const emailOk = (v: string) => /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(v);

function getSecretKey(): string {
  // Current hosted Supabase projects expose named keys as JSON.
  const named = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (named) {
    try {
      const keys = JSON.parse(named);
      if (typeof keys?.default === "string" && keys.default) return keys.default;
    } catch { /* fall through to compatible legacy variables */ }
  }
  return Deno.env.get("SUPABASE_SECRET_KEY") ||
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);
  if (req.headers.get("origin") !== ALLOWED_ORIGIN) return reply({ error: "Origin is not allowed" }, 403);
  if (!(req.headers.get("content-type") || "").toLowerCase().includes("application/json")) {
    return reply({ error: "Content-Type must be application/json" }, 415);
  }

  const turnstileSecret = Deno.env.get("TURNSTILE_SECRET_KEY");
  const supabaseKey = getSecretKey();
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  if (!turnstileSecret || !supabaseKey || !supabaseUrl) {
    console.error("Lead capture is not configured: required server secrets are missing");
    return reply({ error: "Форма временно не настроена" }, 503);
  }

  let x: Record<string, unknown>;
  try {
    const raw = await req.text();
    if (raw.length > 12000) return reply({ error: "Слишком большой запрос" }, 413);
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return reply({ error: "Некорректный запрос" }, 400);
    }
    x = parsed;
  } catch { return reply({ error: "Некорректный запрос" }, 400); }

  // Silent success for the honeypot, without writing data or notifying Telegram.
  if (clean(x.website, 200)) return reply({ ok: true });
  if (x.consent !== true) return reply({ error: "Необходимо согласие на обработку данных" }, 400);

  const code = clean(x.direction_code, 10);
  const productCode = clean(x.product_code, 80);
  const name = clean(x.name, 100);
  const email = clean(x.email, 254).toLowerCase();
  const phone = clean(x.phone, 30);
  const company = clean(x.company, 140);
  const message = clean(x.message, 3000);
  const token = clean(x.turnstile_token, 2048);
  if (!/^DIR-[0-9]{2}$/.test(code) || (productCode && productCode !== "CLAUDE_KIT_STARTER") || name.length < 2 || !emailOk(email) ||
      (phone && !/^\+?[0-9() .-]{7,30}$/.test(phone)) || !message || !token) {
    return reply({ error: "Проверьте обязательные поля" }, 400);
  }

  const verifyBody = new URLSearchParams({ secret: turnstileSecret, response: token });
  const ip = req.headers.get("cf-connecting-ip");
  if (ip) verifyBody.set("remoteip", ip);
  let verdict: Record<string, unknown>;
  try {
    const verify = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: verifyBody,
      signal: AbortSignal.timeout(8000),
    });
    if (!verify.ok) return reply({ error: "Не удалось проверить защиту формы" }, 502);
    verdict = await verify.json();
  } catch {
    return reply({ error: "Сервис проверки временно недоступен" }, 502);
  }
  if (verdict.success !== true || verdict.hostname !== "kapay-revenue-os.pages.dev" ||
      verdict.action !== "lead_submit") {
    return reply({ error: "Проверка защиты не пройдена" }, 403);
  }

  // A new Supabase secret key is an API key, not a JWT:
  // send it in apikey only; never put it in Authorization: Bearer.
  const headers = { apikey: supabaseKey, "Content-Type": "application/json" };
  const directionUrl = new URL("/rest/v1/directions", supabaseUrl);
  directionUrl.search = new URLSearchParams({
    code: "eq." + code, is_active: "eq.true", select: "id", limit: "1",
  }).toString();
  let directions: Array<{ id: string }>;
  try {
    const directionResponse = await fetch(directionUrl, {
      headers, signal: AbortSignal.timeout(8000),
    });
    if (!directionResponse.ok) {
      console.error("Direction lookup failed", directionResponse.status);
      return reply({ error: "Не удалось обработать заявку" }, 502);
    }
    directions = await directionResponse.json();
  } catch {
    return reply({ error: "CRM временно недоступна" }, 502);
  }
  if (!directions[0]?.id) return reply({ error: "Направление недоступно" }, 400);

  const utm = x.utm && typeof x.utm === "object" && !Array.isArray(x.utm)
    ? x.utm as Record<string, unknown> : {};
  const source = clean(utm.source, 100) || "website";
  const campaign = clean(utm.campaign, 160);
  const attribution = {
    source,
    medium: clean(utm.medium, 100),
    campaign,
    term: clean(utm.term, 160),
    content: clean(utm.content, 160),
    gclid: clean(utm.gclid, 200),
    yclid: clean(utm.yclid, 200),
    fbclid: clean(utm.fbclid, 200),
    landing_page: clean(utm.landing_page, 1000),
    referrer: clean(utm.referrer, 500),
  };
  const notes = [
    "Публичная заявка с сайта KAPAY.",
    "Имя: " + name,
    "Email: " + email,
    phone ? "Телефон: " + phone : "",
    company ? "Компания: " + company : "",
    "Сообщение: " + message,
    productCode ? "Интерес к продукту: " + productCode : "",
    "Атрибуция: " + JSON.stringify(attribution),
    "Согласие на обработку данных: получено.",
  ].filter(Boolean).join("\n");

  let saved: Response;
  try {
    saved = await fetch(new URL("/rest/v1/leads", supabaseUrl), {
      method: "POST",
      headers: { ...headers, Prefer: "return=minimal" },
      body: JSON.stringify({
        direction_id: directions[0].id,
        title: "Заявка с сайта: " + name,
        source,
        status: "new",
        notes,
      }),
      signal: AbortSignal.timeout(10000),
    });
  } catch {
    return reply({ error: "CRM временно недоступна. Попробуйте ещё раз." }, 502);
  }
  if (!saved.ok) {
    console.error("Lead insert failed", saved.status, (await saved.text()).slice(0, 400));
    return reply({ error: "Не удалось сохранить заявку" }, 502);
  }

  const bot = Deno.env.get("TELEGRAM_BOT_TOKEN");
  const chat = Deno.env.get("TELEGRAM_CHAT_ID");
  if (bot && chat) {
    const telegramText = [
      "Новая заявка KAPAY",
      "Направление: " + code,
      "Имя: " + name,
      "Email: " + email,
      phone ? "Телефон: " + phone : "",
      company ? "Компания: " + company : "",
      "Запрос: " + message.slice(0, 700),
      productCode ? "Продукт: " + productCode : "",
      "Источник: " + source,
      campaign ? "Кампания: " + campaign : "",
    ].filter(Boolean).join("\n");
    try {
      const sent = await fetch("https://api.telegram.org/bot" + bot + "/sendMessage", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ chat_id: chat, text: telegramText, disable_web_page_preview: true }),
        signal: AbortSignal.timeout(8000),
      });
      if (!sent.ok) console.error("Telegram notification failed", sent.status);
    } catch (error) {
      console.error("Telegram notification error", String(error));
    }
  }
  return reply({ ok: true }, 201);
});
