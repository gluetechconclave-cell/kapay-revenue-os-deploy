import { assertEquals, assertThrows } from "jsr:@std/assert";
import { mapAdmitadAction } from "../_shared/admitad-action-mapper.ts";
import {
  buildSafeRedirectUrl,
  constantTimeEqual,
  normalizeClickMetadata,
  parseTrackingId,
} from "../_shared/affiliate-click-core.ts";

Deno.test("tracking ID accepts bounded opaque identifiers only", () => {
  assertEquals(parseTrackingId(new URL("https://example.test/?tid=0123456789abcdef")), "0123456789abcdef");
  assertEquals(parseTrackingId(new URL("https://example.test/?tid=short")), null);
  assertEquals(parseTrackingId(new URL("https://example.test/?tid=../../etc")), null);
  assertEquals(parseTrackingId(new URL("https://example.test/")), null);
});

Deno.test("redirect uses only stored destination and appends opaque click ref", () => {
  const target = buildSafeRedirectUrl("https://merchant.example/product?utm_source=kapay", "sub_id", "click-ref-123");
  assertEquals(target.origin, "https://merchant.example");
  assertEquals(target.searchParams.get("utm_source"), "kapay");
  assertEquals(target.searchParams.get("sub_id"), "click-ref-123");
});

Deno.test("Admitad SubID4 is added only to standard network tracking links", () => {
  const url = buildSafeRedirectUrl(
    "https://ad.admitad.com/g/abcdef0123456789/?subid=campaign&subid1=content",
    "subid4",
    "550e8400-e29b-41d4-a716-446655440000",
  );
  assertEquals(url.searchParams.get("subid"), "campaign");
  assertEquals(url.searchParams.get("subid1"), "content");
  assertEquals(url.searchParams.get("subid4"), "550e8400-e29b-41d4-a716-446655440000");
  assertThrows(() => buildSafeRedirectUrl(
    "https://merchant.example/product?admitad_uid=d__91201",
    "subid4",
    "550e8400-e29b-41d4-a716-446655440000",
  ));
  assertThrows(() => buildSafeRedirectUrl(
    "https://ad.admitad.com/g/abcdef0123456789/",
    "subid4",
    "short",
  ));
  assertThrows(() => buildSafeRedirectUrl(
    "https://merchant.example/product",
    "admitad_uid",
    "550e8400-e29b-41d4-a716-446655440000",
  ));
});

Deno.test("Admitad SubID4 roundtrips from click redirect into the provider action mapper", async () => {
  const clickRef = "550e8400-e29b-41d4-a716-446655440000";
  const redirect = buildSafeRedirectUrl(
    "https://ad.admitad.com/g/abcdef0123456789/?subid=campaign",
    "subid4",
    clickRef,
  );
  const action = await mapAdmitadAction({
    action_id: "987654321",
    status: "approved",
    status_updated: "08.12.2026 10:00:00",
    subid4: redirect.searchParams.get("subid4"),
    action_type: "sale",
    cart: "100.00",
    payment: "10.00",
    currency: "USD",
    action_date: "08.12.2026 09:00:00",
  }, "UTC");
  if (!action.ok) throw new Error(action.reason);
  assertEquals(action.value.click_ref, clickRef);
  assertEquals(action.value.external_conversion_id, "987654321");
});

Deno.test("redirect refuses non-http protocols and embedded credentials", () => {
  assertThrows(() => buildSafeRedirectUrl("javascript:alert(1)", null, "ref"));
  assertThrows(() => buildSafeRedirectUrl("http://merchant.example/", null, "ref"));
  assertThrows(() => buildSafeRedirectUrl("https://user:pass@merchant.example/", null, "ref"));
  assertThrows(() => buildSafeRedirectUrl("https://localhost/", null, "ref"));
  assertThrows(() => buildSafeRedirectUrl("https://192.168.1.10/", null, "ref"));
  assertThrows(() => buildSafeRedirectUrl("not a url", null, "ref"));
});

Deno.test("invalid click ID parameter is rejected", () => {
  assertThrows(() => buildSafeRedirectUrl("https://merchant.example/", "bad param", "ref"));
  assertThrows(() => buildSafeRedirectUrl("https://merchant.example/", "x".repeat(41), "ref"));
});

Deno.test("metadata is minimized and raw user-agent/query data are not returned", () => {
  const metadata = normalizeClickMetadata(
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) Mobile",
    "https://publisher.example/articles/person%40example.com?email=person@example.com",
  );
  assertEquals(metadata.device_type, "mobile");
  assertEquals(metadata.referrer_host, "publisher.example");
  assertEquals(metadata.landing_path, null);
  assertEquals(metadata.country_code, null);
  assertEquals("userAgent" in metadata, false);
});

Deno.test("safe referrer keeps host and path but discards query and fragment", () => {
  const metadata = normalizeClickMetadata(
    "Mozilla/5.0 (X11; Linux x86_64)",
    "https://publisher.example/editorial/story?token=secret#section",
  );
  assertEquals(metadata.device_type, "desktop");
  assertEquals(metadata.referrer_host, "publisher.example");
  assertEquals(metadata.landing_path, "/editorial/story");
});

Deno.test("ingress token comparison is constant-time for equal-length strings", () => {
  assertEquals(constantTimeEqual("secret-token", "secret-token"), true);
  assertEquals(constantTimeEqual("secret-token", "secret-t0ken"), false);
  assertEquals(constantTimeEqual("short", "longer"), false);
});
