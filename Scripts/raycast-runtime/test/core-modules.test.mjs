// Unit test suite for the core Raycast runtime modules under Scripts/raycast-runtime/src/.
// Runs directly under Node's built-in test runner with zero external dependencies:
//   node --test Scripts/raycast-runtime/test/core-modules.test.mjs

import assert from "node:assert/strict";
import nodeCrypto from "node:crypto";
import { describe, it } from "node:test";

// Preserve Node's globals before importing runtime modules (polyfills.js installs JSC shims).
const origConsole = { ...globalThis.console };
const origTimers = {
  setTimeout: globalThis.setTimeout,
  clearTimeout: globalThis.clearTimeout,
  setInterval: globalThis.setInterval,
  clearInterval: globalThis.clearInterval,
  setImmediate: globalThis.setImmediate,
  clearImmediate: globalThis.clearImmediate,
};

const activeTimers = new Map();
const hostLogs = [];
let fireRuntimeTimer = null;
let invokeHandler = null;
let invokeSyncHandler = null;

globalThis.__valcastHost = {
  invoke(callId, api, method, argsJson) {
    const args = JSON.parse(argsJson);
    if (invokeHandler) {
      invokeHandler(callId, api, method, args);
      return;
    }
    throw new Error(`Unhandled host.invoke(${api}.${method})`);
  },
  invokeSync(api, method, argsJson) {
    const args = JSON.parse(argsJson);
    if (invokeSyncHandler) {
      return invokeSyncHandler(api, method, args);
    }
    if (api === "crypto" && method === "random") {
      return JSON.stringify({
        ok: true,
        value: nodeCrypto.randomBytes(args[0]).toString("base64"),
      });
    }
    if (api === "crypto" && method === "hash") {
      const [algorithm, inputBase64] = args;
      const digest = nodeCrypto
        .createHash(algorithm)
        .update(globalThis.Buffer.from(inputBase64, "base64"))
        .digest("base64");
      return JSON.stringify({ ok: true, value: digest });
    }
    return JSON.stringify({ ok: false, error: `Unhandled sync ${api}.${method}` });
  },
  log(level, text) {
    hostLogs.push({ level, text });
  },
  startTimer(id, ms, repeats) {
    const fn = repeats ? origTimers.setInterval : origTimers.setTimeout;
    const handle = fn(() => fireRuntimeTimer?.(id), ms);
    activeTimers.set(id, { handle, repeats });
  },
  clearTimer(id) {
    const entry = activeTimers.get(id);
    if (!entry) return;
    activeTimers.delete(id);
    if (entry.repeats) origTimers.clearInterval(entry.handle);
    else origTimers.clearTimeout(entry.handle);
  },
};

const hostMod = await import("../src/host.js");
const polyfillsMod = await import("../src/polyfills.js");
fireRuntimeTimer = polyfillsMod.fireTimer;
// Restore Node's console so node:test diagnostics continue printing normally.
Object.assign(globalThis.console, origConsole);

const { EventEmitter } = await import("../src/events.js");
const punycodeMod = await import("../src/punycode.js");
const urlMod = await import("../src/url.js");
const webStreamsMod = await import("../src/web-streams.js");
const { Buffer, bufferModule } = await import("../src/buffer.js");
const streamsMod = await import("../src/streams.js");
const { dgram } = await import("../src/dgram.js");
const wsMod = await import("../src/websocket.js");
const enumsMod = await import("../src/api/enums.generated.js");
const { OAuth } = await import("../src/api/oauth.js");

function withHostInvoke(handler, fn) {
  const prev = invokeHandler;
  invokeHandler = handler;
  return Promise.resolve()
    .then(fn)
    .finally(() => {
      invokeHandler = prev;
    });
}

function withHostInvokeSync(handler, fn) {
  const prev = invokeSyncHandler;
  invokeSyncHandler = handler;
  try {
    return fn();
  } finally {
    invokeSyncHandler = prev;
  }
}

// ─── host.js ────────────────────────────────────────────────────────

describe("raycast-runtime/src/host.js", () => {
  it("settles async hostCall on success, empty payload, error, and synchronous throw", async () => {
    await withHostInvoke(
      (callId, api, method, args) => {
        if (method === "ok") {
          queueMicrotask(() => hostMod.settle(callId, true, JSON.stringify({ echo: args })));
        } else if (method === "void") {
          queueMicrotask(() => hostMod.settle(callId, true, ""));
        } else if (method === "fail") {
          queueMicrotask(() => hostMod.settle(callId, false, "permission denied"));
        } else if (method === "throw") {
          throw new Error("bridge exploded");
        }
      },
      async () => {
        const echoed = await hostMod.hostCall("demo", "ok", [1, "two"]);
        assert.deepEqual(echoed, { echo: [1, "two"] });

        const empty = await hostMod.hostCall("demo", "void");
        assert.equal(empty, undefined);

        await assert.rejects(() => hostMod.hostCall("demo", "fail"), /permission denied/);
        await assert.rejects(() => hostMod.hostCall("demo", "throw"), /bridge exploded/);

        // Unknown callIds are silently ignored.
        assert.doesNotThrow(() => hostMod.settle("999999", true, "{}"));
      },
    );
  });

  it("propagates structured code, errno, and path errors from hostCallSync", () => {
    withHostInvokeSync(
      (api, method) => {
        if (method === "ok") return JSON.stringify({ ok: true, value: 42 });
        if (method === "empty") return "";
        return JSON.stringify({
          ok: false,
          error: "ENOENT: no such file",
          code: "ENOENT",
          errno: -2,
          path: "/tmp/missing",
        });
      },
      () => {
        assert.equal(hostMod.hostCallSync("fs", "ok", []), 42);
        assert.equal(hostMod.hostCallSync("fs", "empty", []), undefined);
        assert.throws(
          () => hostMod.hostCallSync("fs", "read", ["/tmp/missing"]),
          (err) =>
            err instanceof Error &&
            err.code === "ENOENT" &&
            err.errno === -2 &&
            err.path === "/tmp/missing",
        );
      },
    );
  });

  it("formats logs including Errors, circular objects, and describeError headlines", () => {
    hostLogs.length = 0;
    const circular = {};
    circular.self = circular;
    const err = new TypeError("bad input");
    err.stack = "at demo (file.js:1:1)";

    assert.equal(hostMod.describeError(err), "TypeError: bad input\nat demo (file.js:1:1)");
    assert.equal(hostMod.describeError("raw"), "raw");

    const v8Err = new Error("already prefixed");
    v8Err.stack = "Error: already prefixed\n    at foo";
    assert.equal(hostMod.describeError(v8Err), "Error: already prefixed\n    at foo");

    hostMod.log("warn", ["hello", { a: 1 }, undefined, circular, err]);
    assert.equal(hostLogs.length, 1);
    assert.equal(hostLogs[0].level, "warn");
    assert.ok(hostLogs[0].text.includes('hello {"a":1} undefined [object Object] TypeError: bad input'));
  });
});

// ─── events.js ──────────────────────────────────────────────────────

describe("raycast-runtime/src/events.js", () => {
  it("supports on, prependListener, once, off (including once wrapper), emit, and maxListeners", () => {
    const emitter = new EventEmitter();
    const order = [];
    const second = (v) => order.push(`second:${v}`);
    const first = (v) => order.push(`first:${v}`);
    const onceFn = (v) => order.push(`once:${v}`);

    emitter.addListener("ping", second);
    emitter.prependListener("ping", first);
    emitter.once("ping", onceFn);

    assert.equal(emitter.listenerCount("ping"), 3);
    assert.deepEqual(emitter.eventNames(), ["ping"]);
    assert.equal(emitter.getMaxListeners(), 10);
    emitter.setMaxListeners(25);
    assert.equal(emitter.getMaxListeners(), 25);

    assert.equal(emitter.emit("ping", 1), true);
    assert.deepEqual(order, ["first:1", "second:1", "once:1"]);
    assert.equal(emitter.listenerCount("ping"), 2);

    // Removing an unfired once listener by original function reference.
    const removable = () => order.push("never");
    emitter.once("ping", removable);
    emitter.off("ping", removable);
    emitter.emit("ping", 2);
    assert.deepEqual(order, ["first:1", "second:1", "once:1", "first:2", "second:2"]);

    emitter.removeAllListeners("ping");
    assert.equal(emitter.emit("ping", 3), false);
  });

  it("supports static EventEmitter.once, EventEmitter.on async iteration, and AbortSignal", async () => {
    const emitter = new EventEmitter();
    const oncePromise = EventEmitter.once(emitter, "ready");
    emitter.emit("ready", "a", "b");
    assert.deepEqual(await oncePromise, ["a", "b"]);

    const ac = new AbortController();
    const iter = EventEmitter.on(emitter, "tick", { signal: ac.signal });
    emitter.emit("tick", 1);
    emitter.emit("tick", 2);
    const seen = [];
    seen.push((await iter.next()).value);
    seen.push((await iter.next()).value);
    const pending = iter.next();
    ac.abort();
    const afterAbort = await pending;
    assert.deepEqual(seen, [[1], [2]]);
    assert.equal(afterAbort.done, true);
  });
});

// ─── punycode.js ────────────────────────────────────────────────────

describe("raycast-runtime/src/punycode.js", () => {
  it("encodes and decodes RFC 3492 punycode strings, domains, emails, and surrogate pairs", () => {
    assert.equal(punycodeMod.encode("mañana"), "maana-pta");
    assert.equal(punycodeMod.decode("maana-pta"), "mañana");
    assert.equal(punycodeMod.encode("bücher"), "bcher-kva");
    assert.equal(punycodeMod.decode("bcher-kva"), "bücher");

    assert.equal(punycodeMod.toASCII("méxico.mx"), "xn--mxico-bsa.mx");
    assert.equal(punycodeMod.toUnicode("xn--mxico-bsa.mx"), "méxico.mx");
    assert.equal(punycodeMod.toASCII("hola@münchen.de"), "hola@xn--mnchen-3ya.de");
    assert.equal(punycodeMod.toUnicode("hola@xn--mnchen-3ya.de"), "hola@münchen.de");
    // Ideographic full stop normalization
    assert.equal(punycodeMod.toASCII("例え。テスト"), "xn--r8jz45g.xn--zckzah");

    // UCS-2 surrogate pair handling (emoji U+1F680)
    const cps = punycodeMod.ucs2decode("A🚀B");
    assert.deepEqual(cps, [0x41, 0x1f680, 0x42]);
    assert.equal(punycodeMod.ucs2encode(cps), "A🚀B");

    // Invalid punycode throws RangeError
    assert.throws(() => punycodeMod.decode("bad-!!!"), RangeError);
  });
});

// ─── url.js ─────────────────────────────────────────────────────────

describe("raycast-runtime/src/url.js", () => {
  it("parses hierarchical URLs, strips default ports, preserves IPv6, and syncs searchParams", () => {
    const u = new urlMod.URL("https://user:pass@API.Fiscalisto.MX:443/v1/../v1/cfdi?rfc=SAT970701NN3#top");
    assert.equal(u.protocol, "https:");
    assert.equal(u.username, "user");
    assert.equal(u.password, "pass");
    assert.equal(u.hostname, "api.fiscalisto.mx");
    assert.equal(u.port, "");
    assert.equal(u.host, "api.fiscalisto.mx");
    assert.equal(u.origin, "https://api.fiscalisto.mx");
    assert.equal(u.pathname, "/v1/cfdi");
    assert.equal(u.hash, "#top");
    assert.equal(u.searchParams.get("rfc"), "SAT970701NN3");

    // Live mutation sync
    u.searchParams.append("status", "vigente");
    u.searchParams.sort();
    assert.equal(u.search, "?rfc=SAT970701NN3&status=vigente");
    u.search = "?a=1&a=2";
    assert.deepEqual(u.searchParams.getAll("a"), ["1", "2"]);
    u.searchParams.delete("a", "1");
    assert.deepEqual(u.searchParams.getAll("a"), ["2"]);
    u.searchParams.set("a", "9");
    assert.equal(u.search, "?a=9");

    // IPv6 host + explicit non-default port
    const v6 = new urlMod.URL("http://[::1]:8080/health");
    assert.equal(v6.hostname, "[::1]");
    assert.equal(v6.port, "8080");
    assert.equal(v6.origin, "http://[::1]:8080");

    // Relative resolution
    assert.equal(
      new urlMod.URL("../rates?currency=USD", "https://www.banxico.org.mx/sie/v1/series").href,
      "https://www.banxico.org.mx/sie/rates?currency=USD",
    );
    assert.equal(urlMod.URL.canParse("https://valcast.vallepinto.com"), true);
    assert.equal(urlMod.URL.canParse("not a url"), false);
  });

  it("round-trips fileURLToPath / pathToFileURL and rejects unsafe file URLs", () => {
    const special = "/Users/dev/Factura #1?v=2~final.xml";
    const fileUrl = urlMod.pathToFileURL(special);
    assert.equal(fileUrl.protocol, "file:");
    assert.ok(!fileUrl.href.includes("#1"));
    assert.equal(urlMod.fileURLToPath(fileUrl), special);
    assert.equal(urlMod.fileURLToPath("file://localhost/tmp/test%20file.txt"), "/tmp/test file.txt");

    assert.throws(
      () => urlMod.fileURLToPath("https://example.com/a"),
      (err) => err.code === "ERR_INVALID_URL_SCHEME",
    );
    assert.throws(
      () => urlMod.fileURLToPath("file://remote.host/etc/passwd"),
      (err) => err.code === "ERR_INVALID_FILE_URL_HOST",
    );
    assert.throws(
      () => urlMod.fileURLToPath("file:///tmp/a%2Fb"),
      (err) => err.code === "ERR_INVALID_FILE_URL_PATH",
    );
    assert.throws(
      () => urlMod.fileURLToPath("file:///tmp/a", { windows: true }),
      /Windows file paths are not supported/,
    );
    assert.throws(
      () => urlMod.fileURLToPath(12345),
      (err) => err.code === "ERR_INVALID_ARG_TYPE",
    );
  });
});

// ─── buffer.js ──────────────────────────────────────────────────────

describe("raycast-runtime/src/buffer.js", () => {
  it("encodes/decodes utf8, base64, base64url, hex, latin1, and utf16le", () => {
    const utf8 = Buffer.from("México 🚀", "utf8");
    assert.equal(utf8.toString("utf8"), "México 🚀");
    assert.equal(Buffer.byteLength("México 🚀", "utf8"), utf8.length);

    const b64url = utf8.toString("base64url");
    assert.ok(!b64url.includes("+") && !b64url.includes("/") && !b64url.includes("="));
    assert.equal(Buffer.from(b64url, "base64url").toString("utf8"), "México 🚀");

    const hex = Buffer.from("deadbeef", "hex");
    assert.equal(hex.toString("hex"), "deadbeef");
    assert.deepEqual(hex.toJSON(), { type: "Buffer", data: [0xde, 0xad, 0xbe, 0xef] });
    assert.equal(Buffer.from(hex.toJSON()).equals(hex), true);

    const u16 = Buffer.from("Hi", "utf16le");
    assert.deepEqual(Array.from(u16), [0x48, 0x00, 0x69, 0x00]);
    assert.equal(u16.toString("utf16le"), "Hi");

    assert.equal(Buffer.isEncoding("base64url"), true);
    assert.equal(Buffer.isEncoding("ebcdic"), false);
    assert.equal(bufferModule.isBuffer(utf8), true);
  });

  it("reads/writes integers, floats, doubles, BigInts, generic widths, and byte swaps", () => {
    const b = Buffer.alloc(32);
    b.writeInt8(-42, 0);
    assert.equal(b.readInt8(0), -42);

    b.writeUInt16BE(0x1234, 1);
    assert.equal(b.readUInt16BE(1), 0x1234);
    assert.equal(b.readUint16LE(1), 0x3412);

    b.writeInt32LE(-123456789, 4);
    assert.equal(b.readInt32LE(4), -123456789);

    b.writeDoubleBE(Math.PI, 8);
    assert.equal(b.readDoubleBE(8), Math.PI);

    b.writeBigInt64BE(-9007199254740993n, 16);
    assert.equal(b.readBigInt64BE(16), -9007199254740993n);

    // 3-byte signed integer (24-bit)
    b.writeIntBE(-8388608, 24, 3);
    assert.equal(b.readIntBE(24, 3), -8388608);

    // Out-of-range bounds check
    assert.throws(() => b.readUInt32BE(30), (err) => err.code === "ERR_OUT_OF_RANGE");
    assert.throws(() => b.writeUInt8(256, 0), (err) => err.code === "ERR_OUT_OF_RANGE");

    // Byte swaps
    assert.deepEqual(Array.from(Buffer.from([1, 2, 3, 4]).swap16()), [2, 1, 4, 3]);
    assert.deepEqual(Array.from(Buffer.from([1, 2, 3, 4]).swap32()), [4, 3, 2, 1]);
    assert.deepEqual(Array.from(Buffer.from([1, 2, 3, 4, 5, 6, 7, 8]).swap64()), [8, 7, 6, 5, 4, 3, 2, 1]);
    assert.throws(() => Buffer.from([1, 2, 3]).swap16(), RangeError);

    // concat, compare, copy, fill
    const joined = Buffer.concat([Buffer.from("ab"), Buffer.from("cd")], 3);
    assert.equal(joined.toString("utf8"), "abc");
    assert.equal(Buffer.compare(Buffer.from("abc"), Buffer.from("abd")), -1);

    const target = Buffer.alloc(6).fill("xy");
    assert.equal(target.toString("utf8"), "xyxyxy");
    assert.equal(Buffer.from("ZZ").copy(target, 2), 2);
    assert.equal(target.toString("utf8"), "xyZZxy");
  });
});

// ─── web-streams.js ─────────────────────────────────────────────────

describe("raycast-runtime/src/web-streams.js", () => {
  it("streams chunks through TransformStream, enforces reader lock, and aggregates bytes", async () => {
    const source = webStreamsMod.readableStreamOfBytes(new Uint8Array([1, 2, 3, 4, 5]), 2);
    const reader = source.getReader();
    assert.equal(source.locked, true);
    assert.throws(() => source.getReader(), TypeError);
    const first = await reader.read();
    assert.deepEqual(Array.from(first.value), [1, 2]);
    reader.releaseLock();
    assert.equal(source.locked, false);

    const upper = new webStreamsMod.TransformStream({
      transform(chunk, controller) {
        controller.enqueue(chunk.map((b) => b * 10));
      },
      flush(controller) {
        controller.enqueue(new Uint8Array([99]));
      },
    });
    const out = await webStreamsMod.bytesOfReadableStream(source.pipeThrough(upper));
    assert.deepEqual(Array.from(out), [30, 40, 50, 99]);
  });

  it("propagates stream errors through pipeTo and cancels cleanly", async () => {
    let cancelledReason = null;
    const rs = new webStreamsMod.ReadableStream({
      start(c) {
        c.enqueue("a");
      },
      cancel(reason) {
        cancelledReason = reason;
      },
    });
    await rs.cancel("stop");
    assert.equal(cancelledReason, "stop");

    let aborted = null;
    const failing = new webStreamsMod.ReadableStream({
      pull() {
        throw new Error("boom");
      },
    });
    const sink = new webStreamsMod.WritableStream({
      abort(reason) {
        aborted = reason;
      },
    });
    await assert.rejects(() => failing.pipeTo(sink), /boom/);
    assert.match(String(aborted?.message), /boom/);
  });
});

// ─── streams.js ─────────────────────────────────────────────────────

describe("raycast-runtime/src/streams.js", () => {
  it("runs object-mode Readable -> Transform -> Writable pipelines with flush and backpressure", async () => {
    const seen = [];
    const source = streamsMod.Readable.from([1, 2, 3, 4]);
    const doubler = new streamsMod.Transform({
      objectMode: true,
      transform(chunk, _enc, cb) {
        cb(null, chunk * 2);
      },
      flush(cb) {
        cb(null, 999);
      },
    });
    const sink = new streamsMod.Writable({
      objectMode: true,
      highWaterMark: 1,
      write(chunk, _enc, cb) {
        seen.push(chunk);
        queueMicrotask(() => cb(null));
      },
    });

    await streamsMod.pipelinePromise([source, doubler, sink]);
    assert.deepEqual(seen, [2, 4, 6, 8, 999]);
    assert.equal(sink.writableFinished, true);
  });

  it("bridges Node Readable <-> Web ReadableStream and rejects pipeline on mid-stage error", async () => {
    const nodeStream = streamsMod.Readable.from("hello world");
    const webStream = streamsMod.Readable.toWeb(nodeStream);
    const roundTripped = streamsMod.Readable.fromWeb(webStream);
    const chunks = [];
    for await (const chunk of roundTripped) chunks.push(chunk.toString("utf8"));
    assert.equal(chunks.join(""), "hello world");

    const badSource = streamsMod.Readable.from(["ok"]);
    const exploding = new streamsMod.Transform({
      objectMode: true,
      transform(_chunk, _enc, cb) {
        cb(new Error("transform failed"));
      },
    });
    const sink = new streamsMod.PassThrough({ objectMode: true });
    await assert.rejects(() => streamsMod.pipelinePromise([badSource, exploding, sink]), /transform failed/);
    assert.equal(sink.destroyed, true);
  });
});

// ─── dgram.js ───────────────────────────────────────────────────────

describe("raycast-runtime/src/dgram.js", () => {
  function buildMdnsQuery(id, hostname, qtype = 1) {
    const header = Buffer.alloc(12);
    header.writeUInt16BE(id, 0);
    header.writeUInt16BE(1, 4); // QDCOUNT = 1
    const labels = hostname.split(".");
    const nameParts = [];
    for (const label of labels) {
      nameParts.push(Buffer.from([label.length]), Buffer.from(label, "utf8"));
    }
    nameParts.push(Buffer.from([0]));
    const tail = Buffer.alloc(4);
    tail.writeUInt16BE(qtype, 0);
    tail.writeUInt16BE(1, 2); // IN class
    return Buffer.concat([header, ...nameParts, tail]);
  }

  it("resolves mDNS .local A queries via hostCall and rejects non-5353 ports", async () => {
    await withHostInvoke(
      (callId, api, method, args) => {
        assert.equal(api, "dns");
        assert.equal(method, "resolve");
        assert.deepEqual(args, ["printer.local"]);
        queueMicrotask(() => hostMod.settle(callId, true, JSON.stringify(["192.168.1.42"])));
      },
      async () => {
        const socket = dgram.createSocket("udp4");
        await new Promise((resolve) => socket.bind(5353, resolve));
        assert.deepEqual(socket.address(), { address: "0.0.0.0", port: 5353, family: "IPv4" });

        assert.throws(() => socket.send(Buffer.alloc(12), 0, 12, 8080, "127.0.0.1"), /only answers mDNS/);

        const responsePromise = new Promise((resolve) => {
          socket.once("message", (msg, rinfo) => resolve({ msg, rinfo }));
        });
        const query = buildMdnsQuery(0x1a2b, "printer.local");
        socket.send(query, 0, query.length, 5353, "224.0.0.251");

        const { msg, rinfo } = await responsePromise;
        assert.equal(rinfo.port, 5353);
        assert.equal(msg.readUInt16BE(0), 0x1a2b);
        assert.equal(msg.readUInt16BE(2), 0x8400); // QR + AA response flags
        assert.equal(msg.readUInt16BE(6), 1); // ANCOUNT = 1
        // Last 4 bytes of the A record are the resolved IPv4 octets.
        assert.deepEqual(Array.from(msg.subarray(msg.length - 4)), [192, 168, 1, 42]);

        await new Promise((resolve) => socket.close(resolve));
      },
    );
  });
});

// ─── websocket.js ───────────────────────────────────────────────────

describe("raycast-runtime/src/websocket.js", () => {
  it("drives WHATWG WebSocket lifecycle (open, send text/binary, receive, close)", async () => {
    const sent = [];
    let receiveCallIds = [];

    await withHostInvoke(
      (callId, api, method, args) => {
        assert.equal(api, "websocket");
        if (method === "open") {
          queueMicrotask(() => hostMod.settle(callId, true, JSON.stringify({ id: 7, protocol: "v1" })));
        } else if (method === "send") {
          sent.push(args[0]);
          queueMicrotask(() => hostMod.settle(callId, true, ""));
        } else if (method === "receive") {
          receiveCallIds.push(callId);
        } else if (method === "close") {
          sent.push({ closed: args[0] });
          queueMicrotask(() => hostMod.settle(callId, true, ""));
        }
      },
      async () => {
        const ws = new wsMod.WebSocket("wss://echo.example.com", ["v1"]);
        assert.equal(ws.readyState, wsMod.WebSocket.CONNECTING);
        assert.throws(() => ws.send("early"), /not open/);

        await new Promise((resolve) => {
          ws.onopen = resolve;
        });
        assert.equal(ws.readyState, wsMod.WebSocket.OPEN);
        assert.equal(ws.protocol, "v1");

        ws.send("hola");
        ws.send(new Uint8Array([1, 2, 3]));
        // Allow both chained NativeSocket.enqueue calls to flush before closing.
        for (let i = 0; i < 6; i++) await new Promise((r) => queueMicrotask(r));

        // Simulate incoming text message then server close.
        const received = [];
        ws.addEventListener("message", (ev) => received.push(ev.data));
        const closedPromise = new Promise((resolve) => {
          ws.onclose = resolve;
        });

        hostMod.settle(receiveCallIds.shift(), true, JSON.stringify({ type: "text", text: "mundo" }));
        await new Promise((r) => queueMicrotask(r));
        assert.deepEqual(received, ["mundo"]);

        hostMod.settle(
          receiveCallIds.shift(),
          true,
          JSON.stringify({ type: "close", code: 1000, reason: "bye", abnormal: false }),
        );
        const closeEvent = await closedPromise;
        assert.equal(ws.readyState, wsMod.WebSocket.CLOSED);
        assert.equal(closeEvent.code, 1000);
        assert.equal(closeEvent.wasClean, true);
        assert.equal(sent[0].text, "hola");
        assert.equal(sent[1].base64, Buffer.from([1, 2, 3]).toString("base64"));
      },
    );
  });

  it("frames and unmasks RFC 6455 packets including fragmented messages in upgradeToWebSocket", async () => {
    const nativeSent = [];
    const receiveIds = [];

    await withHostInvoke(
      (callId, api, method, args) => {
        assert.equal(api, "websocket");
        if (method === "open") {
          queueMicrotask(() => hostMod.settle(callId, true, JSON.stringify({ id: 9, protocol: "chat" })));
        } else if (method === "send") {
          nativeSent.push(args[0]);
          queueMicrotask(() => hostMod.settle(callId, true, ""));
        } else if (method === "ping") {
          queueMicrotask(() => hostMod.settle(callId, true, ""));
        } else if (method === "receive") {
          receiveIds.push(callId);
        } else if (method === "close") {
          queueMicrotask(() => hostMod.settle(callId, true, ""));
        }
      },
      async () => {
        const { socket, protocol } = await wsMod.upgradeToWebSocket({
          url: "wss://chat.example.com",
          protocols: ["chat"],
          headers: {},
        });
        assert.equal(protocol, "chat");

        // Build two masked fragments ("hel" + "lo") per RFC 6455.
        const makeMasked = (fin, opcode, text, mask) => {
          const payload = Buffer.from(text, "utf8");
          const out = Buffer.alloc(6 + payload.length);
          out[0] = (fin ? 0x80 : 0) | opcode;
          out[1] = 0x80 | payload.length;
          mask.copy(out, 2);
          for (let i = 0; i < payload.length; i++) out[6 + i] = payload[i] ^ mask[i % 4];
          return out;
        };

        const mask = Buffer.from([0x37, 0xfa, 0x21, 0x3d]);
        socket.write(makeMasked(false, 0x1, "hel", mask));
        socket.write(makeMasked(true, 0x0, "lo", mask));
        await new Promise((r) => queueMicrotask(r));
        assert.deepEqual(nativeSent, [{ id: 9, text: "hello" }]);

        // Verify server->client text delivery produces a valid unmasked FIN+TEXT frame.
        const framePromise = new Promise((resolve) => socket.once("data", resolve));
        hostMod.settle(receiveIds.shift(), true, JSON.stringify({ type: "text", text: "ok" }));
        const frame = await framePromise;
        assert.equal(frame[0], 0x81);
        assert.equal(frame[1], 2);
        assert.equal(frame.subarray(2).toString("utf8"), "ok");

        socket.destroy();
      },
    );
  });
});

// ─── api/enums.generated.js & api/oauth.js ──────────────────────────

describe("raycast-runtime/src/api/enums.generated.js & oauth.js", () => {
  it("exposes frozen enums for ActionStyle, Color, Icon, LaunchType, and OAuth.RedirectMethod", () => {
    assert.equal(Object.isFrozen(enumsMod.ActionStyle), true);
    assert.equal(Object.isFrozen(enumsMod.Color), true);
    assert.equal(Object.isFrozen(enumsMod.Icon), true);
    assert.equal(enumsMod.ActionStyle.Destructive, "destructive");
    assert.equal(enumsMod.nestedEnums.OAuth.RedirectMethod.Web, "web");
    assert.equal(enumsMod.nestedEnums.OAuth.RedirectMethod.App, "app");
  });

  it("generates S256 PKCE authorization requests, verifies state, and enforces token expiry margin", async () => {
    assert.throws(
      () => new OAuth.PKCEClient({ redirectMethod: "invalid", providerName: "Demo" }),
      /Unknown redirect method/,
    );

    const client = new OAuth.PKCEClient({
      redirectMethod: OAuth.RedirectMethod.Web,
      providerName: "Fiscalisto",
      providerId: "com.vallepinto.fiscalisto",
    });

    const req = await client.authorizationRequest({
      endpoint: "https://auth.fiscalisto.mx/oauth/authorize",
      clientId: "valcast-cli",
      scope: "cfdi:read",
      extraParameters: { prompt: "consent" },
    });

    // Independently verify RFC 7636 S256 code_challenge === base64url(sha256(codeVerifier)).
    const expectedChallenge = nodeCrypto
      .createHash("sha256")
      .update(req.codeVerifier)
      .digest("base64url");
    assert.equal(req.codeChallenge, expectedChallenge);

    // Web redirect encodes scheme envelope in base64url JSON state.
    const stateEnvelope = JSON.parse(globalThis.Buffer.from(req.state, "base64url").toString("utf8"));
    assert.equal(stateEnvelope.providerName, "Fiscalisto");
    assert.equal(stateEnvelope.scheme, "raycast");

    const authUrl = new URL(req.toURL());
    assert.equal(authUrl.searchParams.get("code_challenge_method"), "S256");
    assert.equal(authUrl.searchParams.get("prompt"), "consent");

    // Successful authorize + state mismatch + error response + token storage round-trip
    let storedTokens = null;
    await withHostInvoke(
      (callId, api, method, args) => {
        assert.equal(api, "oauth");
        if (method === "authorize") {
          const sent = new URL(args[0]).searchParams.get("state");
          const callbackUrl = args[0].includes("mismatch")
            ? "raycast://oauth?code=abc&state=wrong"
            : args[0].includes("denied")
              ? "raycast://oauth?error=access_denied&error_description=User%20cancelled"
              : `raycast://oauth?code=auth-code-123&state=${encodeURIComponent(sent)}`;
          queueMicrotask(() => hostMod.settle(callId, true, JSON.stringify(callbackUrl)));
        } else if (method === "setTokens") {
          storedTokens = args[1];
          queueMicrotask(() => hostMod.settle(callId, true, ""));
        } else if (method === "getTokens") {
          queueMicrotask(() => hostMod.settle(callId, true, JSON.stringify(storedTokens)));
        }
      },
      async () => {
        const res = await client.authorize(req);
        assert.deepEqual(res, { authorizationCode: "auth-code-123" });

        await assert.rejects(
          () => client.authorize({ url: "https://auth.example.com?mismatch=1&state=expected" }),
          /mismatched state/,
        );
        await assert.rejects(
          () => client.authorize({ url: "https://auth.example.com?denied=1&state=expected" }),
          /User cancelled/,
        );

        // Snake-case token normalization + 10-second expiry margin check
        await client.setTokens({
          access_token: "tok_live",
          refresh_token: "ref_live",
          expires_in: 5, // inside the 10s expiry margin -> already considered expired
          scope: ["cfdi:read", "sat:status"],
        });
        const loaded = await client.getTokens();
        assert.equal(loaded.accessToken, "tok_live");
        assert.equal(loaded.refreshToken, "ref_live");
        assert.equal(loaded.scope, "cfdi:read sat:status");
        assert.equal(loaded.isExpired(), true);

        await client.setTokens({ accessToken: "tok_fresh", expiresIn: 3600 });
        assert.equal((await client.getTokens()).isExpired(), false);

        await client.removeTokens();
        assert.equal(await client.getTokens(), undefined);
      },
    );
  });
});
