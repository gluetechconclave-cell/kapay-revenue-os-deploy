const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const root = path.resolve(__dirname, "..");
const html = fs.readFileSync(path.join(root, "index.html"), "utf8");
const payments = fs.readFileSync(path.join(root, "payments.html"), "utf8");
const designSystem = fs.readFileSync(path.join(root, "styles/design-system.css"), "utf8");

const required = [
  ["auth form", 'id="authForm"'],
  ["authenticated app shell", 'id="app"'],
  ["payment workspace section", 'id="payments"'],
  ["payment center iframe", 'src="/payments.html"'],
  ["shared design system", 'href="/styles/design-system.css"'],
  ["category landing implementation", "function openCategoryLanding"],
  ["category workspace implementation", "function openCategoryWorkspace"],
  ["category sidebar renderer", "function renderCategorySidebar"]
];

for (const [label, token] of required) {
  assert.ok(html.includes(token), `Missing frontend contract: ${label} (${token})`);
}

for (const label of ["Обзор", "CRM", "Продажи", "Операции", "Монетизация", "Аналитика"]) {
  assert.ok(html.includes(`>${label} <span`), `Missing top-level category: ${label}`);
}

for (const id of [
  "overview", "leads", "accounts", "contacts", "touchpoints",
  "opportunities", "offers", "delivery_projects", "tasks", "activities",
  "directions", "affiliate", "financial_profile", "payments",
  "intelligence", "assistant"
]) {
  assert.ok(html.includes(`data-tab="${id}"`), `Missing existing workspace tab: ${id}`);
}

assert.ok(payments.includes("<title>KAPAY · Центр выплат</title>"), "Payment center document title changed unexpectedly");
assert.ok(designSystem.includes("prefers-reduced-motion"), "Reduced-motion support is missing");
assert.ok(designSystem.includes(":focus-visible"), "Keyboard focus styling is missing");

const clientFiles = html + "\n" + payments;
assert.doesNotMatch(clientFiles, /service_role\s*[:=]\s*["'][^"']+["']/i,
  "A service_role secret appears to be embedded in browser source");

console.log("KAPAY frontend compatibility contracts passed.");
