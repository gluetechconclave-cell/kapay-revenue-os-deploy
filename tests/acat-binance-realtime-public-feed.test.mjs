import test from "node:test";
import assert from "node:assert/strict";
import {
  normalizeBinanceMessage,
  SequenceIntegrityGate,
  BoundedEventBuffer,
  createBinancePublicFeed
} from "../scripts/acat-binance-realtime-public-feed.mjs";

const trade = (id = 10) => ({
  stream: "btcusdt@trade",
  data: { e: "trade", E: 1797357441000, s: "BTCUSDT", t: id, p: "45000.1", q: "0.01", m: false }
});

const bookTicker = (updateId = 100) => ({
  stream: "btcusdt@bookTicker",
  data: { u: updateId, s: "BTCUSDT", b: "45000", B: "1", a: "45001", A: "2" }
});

test("normalizes public trade with deterministic identity and no execution authority", () => {
  const event = normalizeBinanceMessage(trade(), 1797357441001);
  assert.equal(event.event_id, "binance:spot:BTCUSDT:trade:10");
  assert.match(event.payload_digest, /^sha256:[a-f0-9]{64}$/);
  assert.equal(event.credentials_used, false);
  assert.equal(event.order_capability, false);
  assert.equal(event.execution_authority, false);
});

test("normalizes actual bookTicker payload without synthetic exchange event time", () => {
  const event = normalizeBinanceMessage(bookTicker(77), 1797357441001);
  assert.equal(event.event_type, "book_ticker");
  assert.equal(event.sequence, 77);
  assert.equal(event.exchange_event_time_ms, null);
  assert.equal(event.event_time_source, "capture_time_only");
  assert.equal(event.captured_at_ms, 1797357441001);
});

test("rejects stream-symbol mismatch and malformed events", () => {
  assert.throws(() => normalizeBinanceMessage({
    stream: "ethusdt@trade",
    data: { e: "trade", E: 1000, s: "BTCUSDT", t: 1, p: "1", q: "1", m: false }
  }, 1001), /stream_symbol_mismatch/);
  assert.throws(() => normalizeBinanceMessage({}, 1000), /invalid_combined_stream_message/);
  assert.throws(() => normalizeBinanceMessage({
    stream: "btcusdt@trade",
    data: { e: "trade", E: 1000, s: "BTCUSDT", t: 1, p: "0", q: "1", m: false }
  }, 1001), /invalid_market_value/);
});

test("rejects crossed best bid and ask", () => {
  const event = bookTicker(77);
  event.data.a = "44999";
  assert.throws(() => normalizeBinanceMessage(event, 1001), /crossed_book/);
});

test("bookTicker update-id jumps are not misclassified as sequence gaps", () => {
  const gate = new SequenceIntegrityGate();
  const first = normalizeBinanceMessage(bookTicker(100), 1001);
  const later = normalizeBinanceMessage(bookTicker(108), 1002);
  assert.equal(gate.inspect(first).gap, false);
  const result = gate.inspect(later);
  assert.equal(result.gap, false);
  assert.equal(result.continuity_state, "monotonic_only_snapshot_required");
  assert.equal(result.paper_eligible, false);
  assert.equal(result.decision, "observe");
});

test("trade-id gaps hold the stream until independent reconciliation", () => {
  const gate = new SequenceIntegrityGate();
  gate.inspect(normalizeBinanceMessage(trade(10), 1001));
  const gap = gate.inspect(normalizeBinanceMessage(trade(12), 1002));
  assert.equal(gap.gap, true);
  assert.equal(gap.decision, "hold");
  const next = gate.inspect(normalizeBinanceMessage(trade(13), 1003));
  assert.equal(next.decision, "hold");
  assert.equal(next.paper_eligible, false);
});

test("duplicates are identified and regressions quarantined", () => {
  const gate = new SequenceIntegrityGate();
  gate.inspect(normalizeBinanceMessage(trade(10), 1001));
  assert.equal(gate.inspect(normalizeBinanceMessage(trade(10), 1002)).duplicate, true);
  assert.equal(gate.inspect(normalizeBinanceMessage(trade(9), 1003)).decision, "quarantine");
});

test("adapter never grants Paper eligibility or accepts a caller-supplied proof flag", () => {
  const gate = new SequenceIntegrityGate();
  const result = gate.inspect(normalizeBinanceMessage(trade(10), 1001));
  assert.equal(result.paper_eligible, false);
  class FakeSocket {
    constructor() { this.readyState = 0; this.listeners = {}; }
    addEventListener(name, fn) { this.listeners[name] = fn; }
    emit(name, data) { this.listeners[name]?.(data); }
    close() { this.readyState = 3; this.listeners.close?.(); }
  }
  const feed = createBinancePublicFeed({ WebSocketImpl: FakeSocket });
  assert.equal(feed.status().paper_eligible, false);
  assert.equal(typeof feed.confirmContinuityAfterExternalBackfill, "undefined");
  feed.stop();
});

test("bounded buffer supports explicit acknowledgement", () => {
  const buffer = new BoundedEventBuffer(1);
  assert.equal(buffer.push({ event_id: "a" }), true);
  assert.equal(buffer.acknowledge("a"), true);
  assert.equal(buffer.push({ event_id: "b" }), true);
});

test("feed halts and reports the dropped event on buffer overflow", () => {
  class FakeSocket {
    static instance;
    constructor() { this.readyState = 0; this.listeners = {}; FakeSocket.instance = this; }
    addEventListener(name, fn) { this.listeners[name] = fn; }
    emit(name, data) { this.listeners[name]?.(data); }
    close(code, reason) { this.readyState = 3; this.closeInfo = { code, reason }; this.listeners.close?.(); }
  }
  const health = [];
  const feed = createBinancePublicFeed({
    WebSocketImpl: FakeSocket,
    maxBuffer: 1,
    onEvent: () => false,
    onHealth: state => health.push(state)
  });
  const socket = FakeSocket.instance;
  socket.readyState = 1;
  socket.emit("open");
  socket.emit("message", { data: JSON.stringify(trade(10)) });
  socket.emit("message", { data: JSON.stringify(trade(11)) });
  assert.equal(feed.status().halted, true);
  assert.equal(feed.status().buffer_overflow, true);
  assert.equal(feed.status().paper_eligible, false);
  assert.ok(health.some(state => state.state === "quarantine_buffer_overflow" && state.dropped_event_id));
  assert.equal(socket.closeInfo.code, 1013);
  feed.stop();
});

test("subscription is public read-only and bounded to 20 symbols", () => {
  class FakeSocket {
    static lastUrl = "";
    constructor(url) { FakeSocket.lastUrl = url; this.readyState = 0; this.listeners = {}; }
    addEventListener(name, fn) { this.listeners[name] = fn; }
    close() { this.readyState = 3; this.listeners.close?.(); }
  }
  const feed = createBinancePublicFeed({ symbols: ["BTCUSDT"], WebSocketImpl: FakeSocket });
  assert.match(FakeSocket.lastUrl, /^wss:\/\/stream\.binance\.com:9443\/stream\?/);
  assert.equal(feed.status().order_api_enabled, false);
  assert.equal(feed.status().live_execution_enabled, false);
  feed.stop();
  assert.throws(() => createBinancePublicFeed({
    symbols: Array.from({ length: 21 }, (_, i) => "TKN" + i + "USDT"),
    WebSocketImpl: FakeSocket
  }), /invalid_symbol_subscription/);
});
