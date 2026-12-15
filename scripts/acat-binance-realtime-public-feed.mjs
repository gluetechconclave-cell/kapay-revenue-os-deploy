import { createHash } from "node:crypto";
import { pathToFileURL } from "node:url";

const ALLOWED_HOST = "stream.binance.com";
const MAX_SYMBOLS = 20;

export function stableDigest(value) {
  const sort = (v) => Array.isArray(v) ? v.map(sort) :
    (v && typeof v === "object" ? Object.fromEntries(Object.keys(v).sort().map(k => [k, sort(v[k])])) : v);
  return "sha256:" + createHash("sha256").update(JSON.stringify(sort(value))).digest("hex");
}

export function normalizeBinanceMessage(message, capturedAtMs = Date.now()) {
  if (!message || typeof message !== "object" || !message.data || typeof message.stream !== "string") {
    throw new Error("invalid_combined_stream_message");
  }
  const d = message.data;
  const symbol = String(d.s || "").toUpperCase();
  if (!/^[A-Z0-9]{5,20}$/.test(symbol)) throw new Error("invalid_symbol");
  let event;
  if (d.e === "trade" && Number.isSafeInteger(d.t)) {
    event = { event_type: "trade", sequence: d.t, event_time_ms: d.E,
      price: d.p, quantity: d.q, buyer_is_maker: d.m };
  } else if (d.e === "bookTicker" && Number.isSafeInteger(d.u)) {
    event = { event_type: "book_ticker", sequence: d.u, event_time_ms: d.E || capturedAtMs,
      bid: d.b, bid_quantity: d.B, ask: d.a, ask_quantity: d.A };
  } else {
    throw new Error("unsupported_or_malformed_market_event");
  }
  if (!Number.isSafeInteger(event.event_time_ms) || event.event_time_ms <= 0) {
    throw new Error("invalid_event_timestamp");
  }
  for (const k of ["price", "quantity", "bid", "bid_quantity", "ask", "ask_quantity"]) {
    if (event[k] !== undefined && (!Number.isFinite(Number(event[k])) || Number(event[k]) <= 0)) {
      throw new Error("invalid_market_value");
    }
  }
  if (event.event_type === "book_ticker" && Number(event.bid) > Number(event.ask)) {
    throw new Error("crossed_book");
  }
  const core = { venue: "binance", market: "spot", symbol, source: "binance_public_websocket",
    stream: message.stream, ...event, captured_at_ms: capturedAtMs };
  return { ...core, event_id: `binance:spot:${symbol}:${event.event_type}:${event.sequence}`,
    payload_digest: stableDigest(core), credentials_used: false, account_data: false,
    order_capability: false };
}

export class SequenceIntegrityGate {
  constructor() { this.last = new Map(); this.continuityConfirmed = false; }
  reset() { this.last.clear(); this.continuityConfirmed = false; }
  confirmContinuity() { this.continuityConfirmed = true; }
  inspect(event) {
    const key = `${event.symbol}:${event.event_type}`;
    const previous = this.last.get(key);
    const duplicate = previous !== undefined && event.sequence === previous;
    const regression = previous !== undefined && event.sequence < previous;
    const gap = previous !== undefined && event.sequence > previous + 1;
    if (!duplicate && !regression) this.last.set(key, event.sequence);
    if (gap || regression) this.continuityConfirmed = false;
    return { duplicate, regression, gap,
      paper_eligible: this.continuityConfirmed && !duplicate && !regression && !gap,
      decision: duplicate || regression ? "quarantine" : (gap || !this.continuityConfirmed ? "hold" : "accept") };
  }
}

export class BoundedEventBuffer {
  constructor(maxItems = 5000) {
    if (!Number.isInteger(maxItems) || maxItems < 1) throw new Error("invalid_buffer_capacity");
    this.maxItems = maxItems; this.items = []; this.overflowed = false;
  }
  push(event) {
    if (this.items.length >= this.maxItems) { this.overflowed = true; return false; }
    this.items.push(event); return true;
  }
  drain() { const out = this.items; this.items = []; return out; }
}

export function createBinancePublicFeed({
  symbols = ["BTCUSDT"], WebSocketImpl = globalThis.WebSocket,
  onEvent = () => {}, onHealth = () => {}, maxBuffer = 5000,
  reconnectBaseMs = 500, reconnectMaxMs = 30_000
} = {}) {
  const normalized = [...new Set(symbols.map(s => String(s).toLowerCase()))];
  if (!normalized.length || normalized.length > MAX_SYMBOLS ||
      normalized.some(s => !/^[a-z0-9]{5,20}$/.test(s))) throw new Error("invalid_symbol_subscription");
  if (typeof WebSocketImpl !== "function") throw new Error("WebSocket_unavailable_use_Node_22_plus");
  const streams = normalized.flatMap(s => [`${s}@trade`, `${s}@bookTicker`]);
  const url = `wss://${ALLOWED_HOST}:9443/stream?streams=${streams.join("/")}`;
  const gate = new SequenceIntegrityGate();
  const buffer = new BoundedEventBuffer(maxBuffer);
  let socket = null, stopped = false, reconnectTimer = null, attempts = 0;

  const health = (state, extra = {}) => onHealth({ state, connected: !!socket && socket.readyState === 1,
    continuity_confirmed: gate.continuityConfirmed, buffer_size: buffer.items.length,
    buffer_overflow: buffer.overflowed, credentials_used: false, order_api_enabled: false,
    live_execution_enabled: false, ...extra });

  const connect = () => {
    if (stopped) return;
    try {
      socket = new WebSocketImpl(url);
      health("connecting");
      socket.addEventListener("open", () => { attempts = 0; gate.reset(); health("connected_hold_reconciliation"); });
      socket.addEventListener("message", (msg) => {
        try {
          const raw = JSON.parse(typeof msg.data === "string" ? msg.data : String(msg.data));
          const event = normalizeBinanceMessage(raw);
          const integrity = gate.inspect(event);
          if (integrity.duplicate) return;
          if (!buffer.push(event)) { gate.continuityConfirmed = false; health("hold_buffer_overflow"); return; }
          onEvent({ ...event, integrity, paper_eligible: integrity.paper_eligible });
          health(integrity.decision === "quarantine" ? "quarantine" :
            (integrity.decision === "hold" ? "hold_reconciliation" : "streaming_read_only"));
        } catch (error) { health("quarantine", { reason: error.message }); }
      });
      socket.addEventListener("error", () => health("transport_error"));
      socket.addEventListener("close", () => {
        socket = null; gate.reset();
        if (!stopped) {
          health("disconnected_hold");
          const delay = Math.min(reconnectBaseMs * (2 ** attempts), reconnectMaxMs);
          attempts += 1;
          reconnectTimer = setTimeout(connect, delay);
        }
      });
    } catch (error) {
      socket = null; health("connect_failed", { reason: error.message });
      if (!stopped) {
        const delay = Math.min(reconnectBaseMs * (2 ** attempts), reconnectMaxMs);
        attempts += 1; reconnectTimer = setTimeout(connect, delay);
      }
    }
  };

  connect();
  return {
    url,
    confirmContinuityAfterExternalBackfill(proof) {
      if (!socket || socket.readyState !== 1 || buffer.overflowed) return false;
      const observed = Object.fromEntries(gate.last);
      const validProof = proof && proof.schema === "acat.market-backfill-proof" &&
        proof.complete === true && typeof proof.proof_digest === "string" &&
        /^sha256:[a-f0-9]{64}$/.test(proof.proof_digest) &&
        proof.reconciled_through && Object.keys(observed).length > 0 &&
        Object.entries(observed).every(([key, sequence]) => proof.reconciled_through[key] === sequence);
      if (!validProof) { health("hold_backfill_proof_invalid"); return false; }
      gate.confirmContinuity(); health("continuity_confirmed"); return true;
    },
    drain() { const items = buffer.drain(); health("buffer_drained"); return items; },
    status() { return { connected: !!socket && socket.readyState === 1,
      continuity_confirmed: gate.continuityConfirmed, buffer_size: buffer.items.length,
      buffer_overflow: buffer.overflowed, credentials_used: false, order_api_enabled: false,
      live_execution_enabled: false }; },
    stop() {
      stopped = true; if (reconnectTimer) clearTimeout(reconnectTimer);
      if (socket) socket.close(1000, "operator_stop");
      socket = null; health("stopped");
    }
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const symbolsArg = process.argv.find(a => a.startsWith("--symbols="));
  const symbols = symbolsArg ? symbolsArg.slice("--symbols=".length).split(",") : ["BTCUSDT"];
  const feed = createBinancePublicFeed({
    symbols,
    onEvent: event => process.stdout.write(JSON.stringify({ type: "market_event", ...event }) + "\n"),
    onHealth: state => process.stderr.write(JSON.stringify({ type: "feed_health", ...state }) + "\n")
  });
  process.on("SIGINT", () => { feed.stop(); process.exit(0); });
  process.on("SIGTERM", () => { feed.stop(); process.exit(0); });
}
