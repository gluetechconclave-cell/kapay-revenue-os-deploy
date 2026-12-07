import { assertEquals } from "jsr:@std/assert";
import {
  mapAdmitadAction,
  parseAdmitadWallClock,
  type AdmitadAction,
} from "./admitad-action-mapper.ts";

const baseAction: AdmitadAction = {
  action_id: 241,
  status: "pending",
  status_updated: "2026-12-08 12:10:00",
  subid4: "550e8400-e29b-41d4-a716-446655440000",
  action_type: "sale",
  cart: "1250.50",
  payment: "70.00",
  currency: "RUB",
  action_date: "2026-12-08 11:52:19",
};

Deno.test("Admitad maps action id, SubID4, order value and publisher reward", async () => {
  const result = await mapAdmitadAction(baseAction, "Asia/Jakarta");
  if (!result.ok) throw new Error(result.reason);
  assertEquals(result.value.provider_id, "admitad");
  assertEquals(result.value.external_conversion_id, "241");
  assertEquals(result.value.click_ref, baseAction.subid4);
  assertEquals(result.value.conversion_type, "sale");
  assertEquals(result.value.conversion_status, "pending");
  assertEquals(result.value.amount, 1250.5);
  assertEquals(result.value.commission_amount, 70);
  assertEquals(result.value.currency, "RUB");
  assertEquals(result.value.commission_currency, "RUB");
  assertEquals(result.value.occurred_at, "2026-12-08T04:52:19.000Z");
});

Deno.test("Admitad lead without cart/payment remains nullable, never fabricated as zero", async () => {
  const result = await mapAdmitadAction({
    ...baseAction, action_type: "lead", cart: null, payment: null,
  }, "Asia/Jakarta");
  if (!result.ok) throw new Error(result.reason);
  assertEquals(result.value.amount, null);
  assertEquals(result.value.commission_amount, null);
  assertEquals(result.value.commission_currency, null);
});

Deno.test("Admitad status revisions have deterministic, distinct idempotency keys", async () => {
  const first = await mapAdmitadAction(baseAction, "Asia/Jakarta");
  const retry = await mapAdmitadAction({ ...baseAction }, "Asia/Jakarta");
  const changed = await mapAdmitadAction({
    ...baseAction, status: "approved", status_updated: "2026-12-08 12:20:00",
  }, "Asia/Jakarta");
  if (!first.ok || !retry.ok || !changed.ok) throw new Error("valid action mapping failed");
  assertEquals(first.value.provider_event_id, retry.value.provider_event_id);
  assertEquals(Array.from(first.value.payload_sha256), Array.from(retry.value.payload_sha256));
  assertEquals(first.value.provider_event_id === changed.value.provider_event_id, false);
  assertEquals(first.value.conversion_status, "pending");
  assertEquals(changed.value.conversion_status, "approved");
});

Deno.test("Admitad holds stalled actions as pending and maps declined to rejected", async () => {
  const stalled = await mapAdmitadAction({ ...baseAction, status: "approved_but_stalled" }, "UTC");
  const declined = await mapAdmitadAction({ ...baseAction, status: "declined" }, "UTC");
  const delayed = await mapAdmitadAction({ ...baseAction, status: "confirmed_but_delayed" }, "UTC");
  if (!stalled.ok || !declined.ok || !delayed.ok) throw new Error("valid status mapping failed");
  assertEquals(stalled.value.conversion_status, "pending");
  assertEquals(declined.value.conversion_status, "rejected");
  assertEquals(delayed.value.conversion_status, "approved");
});

Deno.test("Admitad rejects unknown statuses, missing click IDs, and sales without cart", async () => {
  assertEquals((await mapAdmitadAction({ ...baseAction, status: "mystery" }, "UTC")).ok, false);
  assertEquals((await mapAdmitadAction({ ...baseAction, subid4: null }, "UTC")).ok, false);
  assertEquals((await mapAdmitadAction({ ...baseAction, cart: null }, "UTC")).ok, false);
});

Deno.test("Admitad wall-clock times require explicit timezone and reject DST gaps/folds", () => {
  assertEquals(parseAdmitadWallClock("2026-12-08 12:00:00", "Asia/Jakarta"), "2026-12-08T05:00:00.000Z");
  assertEquals(parseAdmitadWallClock("2026-12-08 12:00:00", ""), null);
  assertEquals(parseAdmitadWallClock("2026-03-08 02:30:00", "America/New_York"), null);
  assertEquals(parseAdmitadWallClock("2026-11-01 01:30:00", "America/New_York"), null);
  assertEquals(parseAdmitadWallClock("2026-02-31 12:00:00", "UTC"), null);
});
