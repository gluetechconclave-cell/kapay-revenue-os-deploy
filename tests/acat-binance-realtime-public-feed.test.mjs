import test from "node:test";
import assert from "node:assert/strict";
import { normalizeBinanceMessage, SequenceIntegrityGate, BoundedEventBuffer, createBinancePublicFeed } from "../scripts/acat-binance-realtime-public-feed.mjs";

const trade = (id = 10) => ({ stream: "btcusdt@trade", data: {
  e: "trade", E: 1797357441000, s: "BTCUSDT", t: id, p: "45000.1", q: "0.01", m: false
} });

test("normalizes public trade with deterministic identity and no authority", () => {
  const e = normalizeBinanceMessage(trade(), 1797357441001);
  assert.equal(e.event_id, "binance:spot:BTCUSDT:trade:10");
  assert.match(e.payload_digest, /^sha256:[a-f0-9]{64}$/);
  assert.equal(e.credentials_used, false);
  assert.equal(e.order_capability, false);
});

test("normalizes book ticker and rejects crossed book", () => {
  const msg = { stream: "btcusdt@bookTicker", data: { e:"bookTicker", E:1000, s:"BTCUSDT",
    u:77, b:"45000", B:"1", a:"45001", A:"2" } };
  assert.equal(normalizeBinanceMessage(msg, 1001).event_type, "book_ticker");
  msg.data.a = "44999";
  assert.throws(() => normalizeBinanceMessage(msg, 1001), /crossed_book/);
});

test("rejects malformed and unsupported events", () => {
  assert.throws(() => normalizeBinanceMessage({}, 1000), /invalid_combined_stream_message/);
  assert.throws(() => normalizeBinanceMessage({ stream:"x", data:{e:"aggTrade"} }, 1000), /invalid_symbol|unsupported/);
});

test("sequence gate holds until external continuity confirmation", () => {
  const gate = new SequenceIntegrityGate();
  const e = normalizeBinanceMessage(trade(10), 1797357441001);
  assert.equal(gate.inspect(e).decision, "hold");
  gate.confirmContinuity();
  assert.equal(gate.inspect(normalizeBinanceMessage(trade(11), 1797357441002)).decision, "accept");
});

test("sequence gap forces hold and duplicate is ignored", () => {
  const gate = new SequenceIntegrityGate(); gate.confirmContinuity();
  gate.inspect(normalizeBinanceMessage(trade(10), 1797357441001));
  assert.equal(gate.inspect(normalizeBinanceMessage(trade(12), 1797357441002)).decision, "hold");
  assert.equal(gate.inspect(normalizeBinanceMessage(trade(12), 1797357441003)).duplicate, true);
});


test("continuity confirmation requires a matching external backfill proof", () => {
  class FakeSocket {
    static instance = null;
    constructor() { this.readyState = 0; this.listeners = {}; FakeSocket.instance = this; }
    addEventListener(name, fn) { this.listeners[name] = fn; }
    emit(name, data) { this.listeners[name]?.(data); }
    close() { this.readyState = 3; }
  }
  const feed = createBinancePublicFeed({ symbols:["BTCUSDT"], WebSocketImpl:FakeSocket });
  const ws = FakeSocket.instance;
  ws.readyState = 1;
  ws.emit("open");
  ws.emit("message", { data: JSON.stringify(trade(10)) });
  assert.equal(feed.confirmContinuityAfterExternalBackfill(), false);
  assert.equal(feed.confirmContinuityAfterExternalBackfill({
    schema:"acat.market-backfill-proof", complete:true,
    proof_digest:"sha256:"+"a".repeat(64),
    reconciled_through:{"BTCUSDT:trade":10}
  }), true);
  assert.equal(feed.status().continuity_confirmed, true);
  feed.stop();
});
\ntest("bounded buffer refuses overflow without silently dropping evidence", () => {
  const b = new BoundedEventBuffer(1);
  assert.equal(b.push({ id: 1 }), true);
  assert.equal(b.push({ id: 2 }), false);
  assert.equal(b.overflowed, true);
  assert.equal(b.drain().length, 1);
});

test("subscription is public read-only and symbol-bounded", () => {
  class FakeSocket {
    static lastUrl = "";
    constructor(url) { FakeSocket.lastUrl = url; this.readyState = 0; this.listeners = {}; }
    addEventListener(name, fn) { this.listeners[name] = fn; }
    close() { this.readyState = 3; }
  }
  const feed = createBinancePublicFeed({ symbols:["BTCUSDT"], WebSocketImpl:FakeSocket });
  assert.match(FakeSocket.lastUrl, /^wss:\/\/stream\.binance\.com:9443\/stream\?/);
  assert.equal(feed.status().order_api_enabled, false);
  assert.equal(feed.status().live_execution_enabled, false);
  feed.stop();
  assert.throws(() => createBinancePublicFeed({ symbols:Array.from({ length: 21 }, (_, i) => `TKN${i}USDT`), WebSocketImpl:FakeSocket }), /invalid_symbol_subscription/);
});
