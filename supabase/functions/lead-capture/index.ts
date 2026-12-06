import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const cors = {
  "Access-Control-Allow-Origin": "https://kapay-revenue-os.pages.dev",
  "Access-Control-Allow-Headers": "content-type, apikey",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
};
const reply = (data: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json" } });
const clean = (v: unknown, n: number) => typeof v === "string" ? v.trim().slice(0, n) : "";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);
  if (req.headers.get("origin") !== "https://kapay-revenue-os.pages.dev") return reply({ error: "Origin is not allowed" }, 403);

  const secret = Deno.env.get("TURNSTILE_SECRET_KEY");
  const key = Deno.env.get("SUPABASE_SECRET_KEY") || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const url = Deno.env.get("SUPABASE_URL");
  if (!secret || !key || !url) return reply({ error: "Форма временно не настроена" }, 503);

  let x: Record<string, unknown>;
  try {
    const raw = await req.text();
    if (raw.length > 12000) return reply({ error: "Слишком большой запрос" }, 413);
    x = JSON.parse(raw);
  } catch { return reply({ error: "Некорректный запрос" }, 400); }

  if (clean(x.website, 200)) return reply({ ok: true });
  if (x.consent !== true) return reply({ error: "Необходимо согласие на обработку данных" }, 400);

  const code = clean(x.direction_code, 10);
  const name = clean(x.name, 100);
  const email = clean(x.email, 254).toLowerCase();
  const phone = clean(x.phone, 30);
  const company = clean(x.company, 140);
  const message = clean(x.message, 3000);
  const token = clean(x.turnstile_token, 2048);
  if (!["DIR-01", "DIR-02", "DIR-03", "DIR-04", "DIR-05"].includes(code) ||
      name.length < 2 || !email.includes("@") || !email.includes(".") || !message || !token) {
    return reply({ error: "Проверьте обязательные поля" }, 400);
  }

  const verifyBody = new URLSearchParams({ secret, response: token });
  const ip = req.headers.get("cf-connecting-ip");
  if (ip) verifyBody.set("remoteip", ip);
  const verify = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
    method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: verifyBody,
  });
  const verdict = await verify.json();
  if (!verify.ok || verdict.success !== true || verdict.hostname !== "kapay-revenue-os.pages.dev") return reply({ error: "Проверка защиты не пройдена" }, 403);

  const headers = { apikey: key, Authorization: "Bearer " + key, "Content-Type": "application/json" };
  const directionUrl = new URL("/rest/v1/directions", url);
  directionUrl.search = new URLSearchParams({ code: "eq." + code, is_active: "eq.true", select: "id", limit: "1" }).toString();
  const directionResponse = await fetch(directionUrl, { headers });
  if (!directionResponse.ok) return reply({ error: "Не удалось обработать заявку" }, 502);
  const directions = await directionResponse.json();
  if (!directions[0]?.id) return reply({ error: "Направление недоступно" }, 400);

  const utm = x.utm && typeof x.utm === "object" ? x.utm as Record<string, unknown> : {};
  const source = clean(utm.source, 100) || "website";
  const campaign = clean(utm.campaign, 160);
  const notes = [
    "Публичная заявка с сайта KAPAY.",
    "Имя: " + name, "Email: " + email, phone ? "Телефон: " + phone : "",
    company ? "Компания: " + company : "", "Сообщение: " + message,
    "UTM: " + JSON.stringify({
      source, medium: clean(utm.medium, 100), campaign, term: clean(utm.term, 160),
      content: clean(utm.content, 160), gclid: clean(utm.gclid, 200), yclid: clean(utm.yclid, 200),
      fbclid: clean(utm.fbclid, 200), landing_page: clean(utm.landing_page, 1000),
      referrer: clean(utm.referrer, 500),
    }),
    "Согласие на обработку данных: получено.",
  ].filter(Boolean).join("\n");

  const saved = await fetch(new URL("/rest/v1/leads", url), {
    method: "POST", headers: { ...headers, Prefer: "return=representation" },
    body: JSON.stringify({ direction_id: directions[0].id, title: "Заявка с сайта: " + name, source, status: "new", notes }),
  });
  if (!saved.ok) {
    console.error("Lead insert failed", saved.status, (await saved.text()).slice(0, 400));
    return reply({ error: "Не удалось сохранить заявку" }, 502);
  }

  const bot = Deno.env.get("TELEGRAM_BOT_TOKEN");
  const chat = Deno.env.get("TELEGRAM_CHAT_ID");
  if (bot && chat) {
    const text = [
      "Новая заявка KAPAY", "Направление: " + code, "Имя: " + name, "Email: " + email,
      phone ? "Телефон: " + phone : "", company ? "Компания: " + company : "",
      "Запрос: " + message.slice(0, 700), "Источник: " + source, campaign ? "Кампания: " + campaign : "",
    ].filter(Boolean).join("\n");
    try {
      const sent = await fetch("https://api.telegram.org/bot" + bot + "/sendMessage", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ chat_id: chat, text, disable_web_page_preview: true }),
      });
      if (!sent.ok) console.error("Telegram notification failed", sent.status);
    } catch (error) { console.error("Telegram notification error", error); }
  }
  return reply({ ok: true }, 201);
});
