import { assertEquals, assertRejects } from "jsr:@std/assert";
import { runScheduledSync } from "./index.ts";

Deno.test("scheduler stays inert unless explicitly enabled", async () => {
  let called = false;
  await runScheduledSync({ SYNC_ENABLED: "false" }, async () => {
    called = true;
    return new Response("{}");
  });
  assertEquals(called, false);
});

Deno.test("scheduler refuses incomplete credentials", async () => {
  await assertRejects(
    () => runScheduledSync({ SYNC_ENABLED: "true", SYNC_ENDPOINT: "https://demo.supabase.co/functions/v1/admitad-sync" }),
    Error,
    "scheduler_configuration_incomplete",
  );
});

Deno.test("scheduler validates HTTPS Supabase endpoint and exact function path", async () => {
  await assertRejects(
    () => runScheduledSync({
      SYNC_ENABLED: "true",
      SYNC_ENDPOINT: "http://demo.supabase.co/functions/v1/admitad-sync",
      SYNC_TOKEN: "secret",
    }),
    Error,
    "scheduler_endpoint_invalid",
  );
  await assertRejects(
    () => runScheduledSync({
      SYNC_ENABLED: "true",
      SYNC_ENDPOINT: "https://evil.example/functions/v1/admitad-sync",
      SYNC_TOKEN: "secret",
    }),
    Error,
    "scheduler_endpoint_invalid",
  );
  await assertRejects(
    () => runScheduledSync({
      SYNC_ENABLED: "true",
      SYNC_ENDPOINT: "https://demo.supabase.co/functions/v1/admitad-sync?token=secret",
      SYNC_TOKEN: "secret",
    }),
    Error,
    "scheduler_endpoint_invalid",
  );
});

Deno.test("scheduler posts token only in header and requires committed cursor", async () => {
  let calledUrl = "";
  let calledInit: RequestInit | undefined;
  await runScheduledSync({
    SYNC_ENABLED: "true",
    SYNC_ENDPOINT: "https://demo.supabase.co/functions/v1/admitad-sync",
    SYNC_TOKEN: "opaque-test-token",
  }, async (input, init) => {
    calledUrl = String(input);
    calledInit = init;
    return Response.json({ ok: true, cursor_committed: true });
  });
  assertEquals(calledUrl, "https://demo.supabase.co/functions/v1/admitad-sync");
  assertEquals(calledInit?.method, "POST");
  assertEquals(new Headers(calledInit?.headers).get("x-kapay-sync-token"), "opaque-test-token");
  assertEquals(calledUrl.includes("opaque-test-token"), false);
});

Deno.test("scheduler fails the Cron invocation on non-success or uncommitted response", async () => {
  await assertRejects(
    () => runScheduledSync({
      SYNC_ENABLED: "true",
      SYNC_ENDPOINT: "https://demo.supabase.co/functions/v1/admitad-sync",
      SYNC_TOKEN: "opaque-test-token",
    }, async () => new Response("{}", { status: 503 })),
    Error,
    "scheduled_sync_failed",
  );
  await assertRejects(
    () => runScheduledSync({
      SYNC_ENABLED: "true",
      SYNC_ENDPOINT: "https://demo.supabase.co/functions/v1/admitad-sync",
      SYNC_TOKEN: "opaque-test-token",
    }, async () => Response.json({ ok: true, cursor_committed: false })),
    Error,
    "scheduled_sync_not_committed",
  );
});
