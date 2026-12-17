import { createHash } from "node:crypto";
import { pathToFileURL } from "node:url";

const ALLOWED_HOST = "stream.binance.com";
const MAX_SYMBOLS = 20;

export function stableDigest(value) {
  const sort = (v) => Array.isArray(v) ? v.map(sort) :
    (v && typeof v === "object" ? Object.fromEntries(Object.keys(v).sort().map(k => [k, sort(v[k])])) : v);
  return "sha256:" + createHash("sha256").update(JSON.stringify(sort(value))).digest("hex");
}

function positiveNumber(value, field) {
  const n = Number(value);
  if (!Number.isFinite(n) || n <= 0) throw new Error("invalid_market_value:" + field);
  return value;
}

export function normalizeBinanceMessage(message, capturedAtMs = Date.now()) {
  if (!message || typeof message !== "object" || !message.data ||
      typeof message.stream !== "string" || !Number.isSafeInteger(capturedAtMs) || capturedAtMs <= 0) {
    throw new Error("invalid_combined_stream_message");
  }
  const d = message.data;
  const symbol = String(d.s || "").toUpperCase();
  if (!/^[A-Z0-9]{5,20}$/.test(symbol)) throw new Error("invalid_symbol");

  const stream = message.stream.toLowerCase();
  let event;
  if (stream.endsWith("@trade") && d.e === "trade" && Number.isSafeInteger(d.t)) {
    if (stream !== symbol.toLowerCase() + "@trade") throw new Error("stream_symbol_mismatch");
    if (!Number.isSafeInteger(d.E) || d.E <= 0) throw new Error("invalid_event_timestamp");
    event = {
      event_type: "trade",
      sequence: d.t,
      exchange_event_time_ms: d.E,
      event_time_source: "exchange_event_time",
      price: positiveNumber(d.p, "price"),
      quantity: positiveNumber(d.q, "quantity"),
      buyer_is_maker: d.m === true
    };
  } else if (stream.endsWith("@bookticker") && Number.isSafeInteger(d.u)) {
    // Binance bookTicker payloads do not guarantee e/E fields; infer the type from the stream name.
    if (stream !== symbol.toLowerCase() + "@bookticker") throw new Error("stream_symbol_mismatch");
    event = {
      event_type: "book_ticker",
      sequence: d.u,
      exchange_event_time_ms: null,
      event_time_source: "capture_time_only",
      bid: positiveNumber(d.b, "bid"),
      bid_quantity: positiveNumber(d.B, "bid_quantity"),
      ask: positiveNumber(d.a, "ask"),
      ask_quantity: positiveNumber(d.A, "ask_quantity")
    };
  } else {
    throw new Error("unsupported_or_malformed_market_event");
  }

  if (event.event_type === "book_ticker" && Number(event.bid) > Number(event.ask)) {
    throw new Error("crossed_book");
  }
  const core = {
    venue: "binance",
    market: "spot",
    symbol,
    source: "binance_public_websocket",
    stream: message.stream,
    ...event,
    captured_at_ms: capturedAtMs
  };
  return {
    ...core,
    event_id: "binance:spot:" + symbol + ":" + event.event_type + ":" + event.sequence,
    payload_digest: stableDigest(core),
    credentials_used: false,
    account_data: false,
    order_capability: false,
    execution_authority: false
  };
}

export class SequenceIntegrityGate {
  constructor() { this.last = new Map(); this.tradeGapObserved = new Set(); }

  reset() {
    this.last.clear();
    this.tradeGapObserved.clear();
  }

  inspect(event) {
    const key = event.symbol + ":" + event.event_type;
    const previous = this.last.get(key);
    const duplicate = previous !== undefined && event.sequence === previous;
    const regression = previous !== undefined && event.sequence < previous;
    // Trade IDs are sequential per symbol. bookTicker update IDs are monotonic observations,
    // not a contiguous sequence: skipped IDs do not prove missing best-bid/ask messages.
    const gap = event.event_type === "trade" && previous !== undefined && event.sequence > previous + 1;
    if (gap) this.tradeGapObserved.add(key);
    if (!duplicate && !regression) this.last.set(key, event.sequence);

    const continuityState = event.event_type === "book_ticker"
      ? "monotonic_only_snapshot_required"
      : (this.tradeGapObserved.has(key) ? "gap_observed_reconciliation_required" : "unverified");
    const decision = duplicate ? "duplicate" : regression ? "quarantine" :
      (this.tradeGapObserved.has(key) ? "hold" : "observe");
    return {
      duplicate,
      regression,
      gap,
      continuity_state: continuityState,
      decision,
      paper_eligible: false,
      execution_authority: false
    };
  }
}

export class BoundedEventBuffer {
  constructor(maxItems = 5000) {
    if (!Number.isInteger(maxItems) || maxItems < 1) throw new Error("invalid_buffer_capacity");
    this.maxItems = maxItems;
    this.items = [];
    this.overflowed = false;
  }

  push(event) {
    if (this.items.length >= this.maxItems) {
      this.overflowed = true;
      return false;
    }
    this.items.push(event);
    return true;
  }

  acknowledge(eventId) {
    const index = this.items.findIndex(item => item.event_id === eventId);
    if (index < 0) return false;
    this.items.splice(index, 1);
    return true;
  }

  drain() {
    const out = this.items;
    this.items = [];
    return out;
  }
}

export function createBinancePublicFeed({
  symbols = ["BTCUSDT"],
  WebSocketImpl = globalThis.WebSocket,
  onEvent = () => false,
  onHealth = () => {},
  maxBuffer = 5000,
  reconnectBaseMs = 500,
  reconnectMaxMs = 30000
} = {}) {
  const normalized = [...new Set(symbols.map(s => String(s).toLowerCase()))];
  if (!normalized.length || normalized.length > MAX_SYMBOLS ||
      normalized.some(s => !/^[a-z0-9]{5,20}$/.test(s))) {
    throw new Error("invalid_symbol_subscription");
  }
  if (typeof WebSocketImpl !== "function") throw new Error("WebSocket_unavailable_use_Node_22_plus");
  if (!Number.isInteger(maxBuffer) || maxBuffer < 1 ||
      !Number.isFinite(reconnectBaseMs) || reconnectBaseMs < 0 ||
      !Number.isFinite(reconnectMaxMs) || reconnectMaxMs < reconnectBaseMs) {
    throw new Error("invalid_feed_limits");
  }

  const streams = normalized.flatMap(s => [s + "@trade", s + "@bookTicker"]);
  const url = "wss://" + ALLOWED_HOST + ":9443/stream?streams=" + streams.join("/");
  const gate = new SequenceIntegrityGate();
  const buffer = new BoundedEventBuffer(maxBuffer);
  let socket = null;
  let stopped = false;
  let halted = false;
  let reconnectTimer = null;
  let attempts = 0;

  const health = (state, extra = {}) => onHealth({
    state,
    connected: !!socket && socket.readyState === 1,
    halted,
    buffer_size: buffer.items.length,
    buffer_overflow: buffer.overflowed,
    paper_eligible: false,
    execution_authority: false,
    credentials_used: false,
    order_api_enabled: false,
    live_execution_enabled: false,
    ...extra
  });

  const connect = () => {
    if (stopped || halted) return;
    try {
      socket = new WebSocketImpl(url);
      health("connecting");
      socket.addEventListener("open", () => {
        attempts = 0;
        gate.reset();
        health("connected_unverified");
      });
      socket.addEventListener("message", (msg) => {
        try {
          const raw = JSON.parse(typeof msg.data === "string" ? msg.data : String(msg.data));
          const event = normalizeBinanceMessage(raw);
          const integrity = gate.inspect(event);
          if (integrity.duplicate) return;
          const envelope = { ...event, integrity, paper_eligible: false, execution_authority: false };
          if (!buffer.push(envelope)) {
            halted = true;
            health("quarantine_buffer_overflow", { dropped_event_id: event.event_id });
            if (socket) socket.close(1013, "bounded_buffer_overflow");
            return;
          }
          try {
            if (onEvent(envelope) === true) buffer.acknowledge(event.event_id);
          } catch (error) {
            halted = true;
            health("quarantine_consumer_error", { reason: String(error?.message || error) });
            if (socket) socket.close(1011, "consumer_error");
            return;
          }
          health(integrity.decision === "quarantine" ? "quarantine" :
            (integrity.decision === "hold" ? "hold_reconciliation" : "observing_unverified"),
            { continuity_state: integrity.continuity_state });
        } catch (error) {
          health("quarantine_invalid_event", { reason: String(error?.message || error) });
        }
      });
      socket.addEventListener("error", () => health("transport_error"));
      socket.addEventListener("close", () => {
        socket = null;
        gate.reset();
        if (!stopped && !halted) {
          health("disconnected_unverified");
          const delay = Math.min(reconnectBaseMs * (2 ** attempts), reconnectMaxMs);
          attempts += 1;
          reconnectTimer = setTimeout(connect, delay);
        }
      });
    } catch (error) {
      socket = null;
      health("connect_failed", { reason: String(error?.message || error) });
      if (!stopped && !halted) {
        const delay = Math.min(reconnectBaseMs * (2 ** attempts), reconnectMaxMs);
        attempts += 1;
        reconnectTimer = setTimeout(connect, delay);
      }
    }
  };

  connect();
  return {
    url,
    acknowledge: eventId => buffer.acknowledge(eventId),
    drain: () => buffer.drain(),
    status: () => ({
      connected: !!socket && socket.readyState === 1,
      halted,
      buffer_size: buffer.items.length,
      buffer_overflow: buffer.overflowed,
      paper_eligible: false,
      execution_authority: false,
      credentials_used: false,
      order_api_enabled: false,
      live_execution_enabled: false
    }),
    stop() {
      stopped = true;
      if (reconnectTimer) clearTimeout(reconnectTimer);
      if (socket) socket.close(1000, "operator_stop");
      socket = null;
      health("stopped");
    }
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const symbolsArg = process.argv.find(a => a.startsWith("--symbols="));
  const symbols = symbolsArg ? symbolsArg.slice("--symbols=".length).split(",") : ["BTCUSDT"];
  let feed;
  feed = createBinancePublicFeed({
    symbols,
    onEvent: event => process.stdout.write(JSON.stringify({ type: "market_event", ...event }) + "\n"),
    onHealth: state => process.stderr.write(JSON.stringify({ type: "feed_health", ...state }) + "\n")
  });
  process.on("SIGINT", () => { feed.stop(); process.exit(0); });
  process.on("SIGTERM", () => { feed.stop(); process.exit(0); });
}
