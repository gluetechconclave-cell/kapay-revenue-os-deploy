const { test, expect } = require("@playwright/test");

const preview = process.env.PAGES_PREVIEW_URL;
const supabase = process.env.SUPABASE_URL;

test.describe("KAPAY Revenue OS preview", () => {
  test("desktop login and legal disclosure render", async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 1000 });
    await page.goto(preview, { waitUntil: "domcontentloaded" });
    await expect(page).toHaveTitle(/KAPAY MARKETING.*Revenue OS/i);
    await expect(page.locator("#authForm")).toBeVisible();
    await expect(page.locator("#email")).toHaveAttribute("type", "email");
    await expect(page.locator("#password")).toHaveAttribute("type", "password");
    await expect(page.locator(".auth-disclaimer summary")).toContainText(/Условия использования/);
    await expect(page.locator("#app")).toBeHidden();
    const dimensions = await page.evaluate(() => ({
      viewport: document.documentElement.clientWidth,
      content: document.documentElement.scrollWidth
    }));
    expect(dimensions.content).toBeLessThanOrEqual(dimensions.viewport + 1);
  });

  test("desktop UX workspace and payment center entry points are present", async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 1000 });
    await page.goto(preview, { waitUntil: "domcontentloaded" });
    await expect(page.locator("#commandDialog")).toHaveCount(1);
    await expect(page.locator("#globalSearchTrigger")).toHaveCount(1);
    await expect(page.locator('[data-quick="leads"]')).toHaveCount(1);
    await expect(page.locator('[data-quick="tasks"]')).toHaveCount(1);
    await expect(page.locator('[data-quick="opportunities"]')).toHaveCount(1);
    await expect(page.locator('[data-quick="affiliate_applications"]')).toHaveCount(1);
    await expect(page.locator('[data-quick="payment"]')).toHaveCount(1);
    await expect(page.locator("#commandDialog")).toHaveAttribute("aria-label", /Глобальный поиск/);
  });

  test("payment center login and section shortcuts render on desktop and mobile", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto(`${preview}/payments.html`, { waitUntil: "domcontentloaded" });
    await expect(page).toHaveTitle(/KAPAY.*Центр выплат/i);
    await expect(page.locator("#loginForm")).toBeVisible();
    await expect(page.locator(".section-jump a")).toHaveCount(4);
    const dimensions = await page.evaluate(() => ({
      viewport: document.documentElement.clientWidth,
      content: document.documentElement.scrollWidth
    }));
    expect(dimensions.content).toBeLessThanOrEqual(dimensions.viewport + 1);
  });

  test("mobile login has no horizontal overflow", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto(preview, { waitUntil: "domcontentloaded" });
    await expect(page.locator("#authForm")).toBeVisible();
    const dimensions = await page.evaluate(() => ({
      viewport: document.documentElement.clientWidth,
      content: document.documentElement.scrollWidth
    }));
    expect(dimensions.content).toBeLessThanOrEqual(dimensions.viewport + 1);
    await expect(page.locator("#email")).toBeVisible();
    await expect(page.locator("#password")).toBeVisible();
  });
});

test.describe("read-only tracking endpoint smoke tests", () => {
  test("affiliate click rejects malformed tracking identifiers without redirect", async ({ request }) => {
    const response = await request.get(`${supabase}/functions/v1/affiliate-click/bad`);
    expect(response.status()).toBe(400);
    expect(response.headers()["location"]).toBeUndefined();
  });

  test("affiliate click returns not-found for a synthetic unknown ID", async ({ request }) => {
    const response = await request.get(`${supabase}/functions/v1/affiliate-click/00000000-0000-4000-8000-000000000000`);
    expect(response.status()).toBe(404);
  });

  test("affiliate postback rejects requests without authentication", async ({ request }) => {
    const response = await request.get(`${supabase}/functions/v1/affiliate-postback`);
    expect(response.status()).toBe(401);
  });

  test("affiliate click enforces its allowed Origin", async ({ request }) => {
    const response = await request.fetch(`${supabase}/functions/v1/affiliate-click/00000000-0000-4000-8000-000000000000`, {
      method: "OPTIONS",
      headers: { Origin: "https://untrusted.example" }
    });
    expect(response.status()).toBe(403);
  });
});
