import { assertEquals, assertThrows } from "jsr:@std/assert";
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
