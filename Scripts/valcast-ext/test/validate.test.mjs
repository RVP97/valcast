import test from "node:test";
import assert from "node:assert/strict";
import { REFERENCE_MANIFESTS, WIRE_PROTOCOL_FIXTURES } from "../samples.mjs";
import {
  MAX_WIRE_FRAME_BYTES,
  decodeWireFrames,
  diffCapabilities,
  encodeWireFrame,
  isHostAllowed,
  isLocalOrPrivateHost,
  validateManifest,
  validateWireMessage,
} from "../validate.mjs";

function clone(obj) {
  return structuredClone(obj);
}

test("all three RFC reference manifests (banxico, fiscalisto, mailroom) validate cleanly", () => {
  for (const [name, manifest] of Object.entries(REFERENCE_MANIFESTS)) {
    const result = validateManifest(manifest);
    assert.equal(result.ok, true, `${name} failed: ${JSON.stringify(result.errors)}`);
    assert.deepEqual(result.errors, []);
  }
});

test("rejects unsupported apiVersion, invalid or reserved reverse-DNS IDs, and disallowed runtime kinds", () => {
  const bad = clone(REFERENCE_MANIFESTS.banxico);
  bad.apiVersion = 2;
  bad.id = "com.rovapin.valcast.spoof";
  bad.runtime.kind = "dylib";
  bad.runtime.entrypoint = "../escape/evil";
  bad.runtime.idleTimeoutSeconds = 45;

  const result = validateManifest(bad);
  assert.equal(result.ok, false);
  const codes = new Set(result.errors.map((e) => e.code));
  assert.ok(codes.has("UNSUPPORTED_API_VERSION"));
  assert.ok(codes.has("RESERVED_ID"));
  assert.ok(codes.has("DISALLOWED_RUNTIME_KIND"));
  assert.ok(codes.has("INVALID_ENTRYPOINT"));
  assert.ok(codes.has("INVALID_IDLE_TIMEOUT"));

  const shortId = clone(REFERENCE_MANIFESTS.banxico);
  shortId.id = "OnlyTwo.Segments";
  assert.ok(validateManifest(shortId).errors.some((e) => e.code === "INVALID_ID"));
});

test("enforces default-deny capabilities and rejects disallowed capabilities, wildcards, RFC1918/localhost, and shell interpreters", () => {
  const missingCaps = clone(REFERENCE_MANIFESTS.banxico);
  delete missingCaps.capabilities;
  assert.ok(validateManifest(missingCaps).errors.some((e) => e.code === "MISSING_CAPABILITIES"));

  const hostile = clone(REFERENCE_MANIFESTS.banxico);
  hostile.capabilities.ai = true;
  hostile.capabilities.accessibility = true;
  hostile.capabilities.network = {
    hosts: ["*.banxico.org.mx", "127.0.0.1", "192.168.1.10", "printer.local", "https://api.example.com/v1"],
    methods: ["GET", "*"],
    allowLocalNetwork: false,
  };
  hostile.capabilities.keychain = { keys: ["sie_*"] };
  hostile.capabilities.filesystem = "full";
  hostile.capabilities.shell = { binaries: ["/bin/sh", "relative/bin", "/usr/bin/*"] };
  hostile.capabilities.valcast = { appCore: true, agentMcp: true };

  const result = validateManifest(hostile);
  assert.equal(result.ok, false);
  const codes = new Set(result.errors.map((e) => e.code));
  assert.ok(codes.has("DISALLOWED_CAPABILITY"));
  assert.ok(codes.has("INVALID_NETWORK_HOST"));
  assert.ok(codes.has("INVALID_HTTP_METHOD"));
  assert.ok(codes.has("INVALID_KEYCHAIN_KEY"));
  assert.ok(codes.has("DISALLOWED_FILESYSTEM_CAPABILITY"));
  assert.ok(codes.has("DISALLOWED_SHELL_INTERPRETER"));
  assert.ok(codes.has("INVALID_SHELL_BINARY"));
  assert.ok(codes.has("DISALLOWED_VALCAST_CAPABILITY"));
});

test("allows private/local network host ONLY when allowLocalNetwork is explicitly true and still enforces https: for public hosts", () => {
  const local = clone(REFERENCE_MANIFESTS.banxico);
  local.capabilities.network = {
    hosts: ["localhost", "192.168.1.20", "fcm.googleapis.com", "fdic.gov"],
    methods: ["GET"],
    allowLocalNetwork: true,
  };
  const result = validateManifest(local);
  assert.equal(result.ok, true, JSON.stringify(result.errors));

  assert.equal(isHostAllowed("http://localhost:8080/ping", local.capabilities.network, "GET").allowed, true);
  assert.equal(isHostAllowed("http://192.168.1.20/api", local.capabilities.network, "GET").allowed, true);
  assert.equal(isHostAllowed("https://fcm.googleapis.com/v1/send", local.capabilities.network, "GET").allowed, true);
  // Plaintext http: must remain blocked for public hosts even when allowLocalNetwork is true.
  assert.equal(isHostAllowed("http://fcm.googleapis.com/v1/send", local.capabilities.network, "GET").allowed, false);
  assert.equal(isHostAllowed("http://fdic.gov/", local.capabilities.network, "GET").allowed, false);
  assert.equal(isHostAllowed("https://evil.example/steal", local.capabilities.network, "GET").allowed, false);
  assert.equal(isHostAllowed("http://localhost:8080/ping", local.capabilities.network, "POST").allowed, false);

  // Without allowLocalNetwork, HTTP and loopback are strictly blocked, while public fc*/fd* domains pass.
  const strictManifest = clone(REFERENCE_MANIFESTS.banxico);
  strictManifest.capabilities.network = {
    hosts: ["www.banxico.org.mx", "fcm.googleapis.com", "fdic.gov"],
    methods: ["GET"],
    allowLocalNetwork: false,
  };
  assert.equal(validateManifest(strictManifest).ok, true);
  const strictNet = strictManifest.capabilities.network;
  assert.equal(isHostAllowed("https://www.banxico.org.mx/SieAPIRest", strictNet, "GET").allowed, true);
  assert.equal(isHostAllowed("https://fcm.googleapis.com/v1", strictNet, "GET").allowed, true);
  assert.equal(isHostAllowed("https://fdic.gov/", strictNet, "GET").allowed, true);
  assert.equal(isHostAllowed("http://www.banxico.org.mx/SieAPIRest", strictNet, "GET").allowed, false);
  assert.equal(isHostAllowed("https://127.0.0.1/", strictNet, "GET").allowed, false);
  assert.equal(isHostAllowed("https://sub.www.banxico.org.mx/", strictNet, "GET").allowed, false);
});

test("isLocalOrPrivateHost distinguishes public fc*/fd* domains from IPv6 ULA, link-local, and IPv4-mapped loopback/private addresses", () => {
  assert.equal(isLocalOrPrivateHost("fcm.googleapis.com"), false);
  assert.equal(isLocalOrPrivateHost("fdic.gov"), false);
  assert.equal(isLocalOrPrivateHost("fe80.example.com"), false);
  assert.equal(isLocalOrPrivateHost("2606:4700:4700::1111"), false);
  assert.equal(isLocalOrPrivateHost("::ffff:8.8.8.8"), false);
  assert.equal(isLocalOrPrivateHost("::ffff:808:808"), false);

  assert.equal(isLocalOrPrivateHost("::1"), true);
  assert.equal(isLocalOrPrivateHost("[::1]"), true);
  assert.equal(isLocalOrPrivateHost("fe80::1"), true);
  assert.equal(isLocalOrPrivateHost("fe80::1%en0"), true);
  assert.equal(isLocalOrPrivateHost("fc00::1"), true);
  assert.equal(isLocalOrPrivateHost("fd12:3456:789a::1"), true);
  assert.equal(isLocalOrPrivateHost("::ffff:127.0.0.1"), true);
  assert.equal(isLocalOrPrivateHost("::ffff:7f00:1"), true);
  assert.equal(isLocalOrPrivateHost("[::ffff:7f00:1]"), true);
  assert.equal(isLocalOrPrivateHost("::ffff:192.168.1.10"), true);
  assert.equal(isLocalOrPrivateHost("::ffff:c0a8:10a"), true);
  assert.equal(isLocalOrPrivateHost("::ffff:10.0.0.1"), true);
});

test("enforces secret preference rules and rejects legacy password preferences and hardcoded defaults", () => {
  const legacy = clone(REFERENCE_MANIFESTS.banxico);
  legacy.preferences[0].type = "password";
  assert.ok(validateManifest(legacy).errors.some((e) => e.code === "LEGACY_PASSWORD_PREFERENCE"));

  const hardcodedSecret = clone(REFERENCE_MANIFESTS.banxico);
  hardcodedSecret.preferences[0].default = "super-secret-leaked-token";
  assert.ok(validateManifest(hardcodedSecret).errors.some((e) => e.code === "SECRET_DEFAULT_FORBIDDEN"));

  const missingKeychain = clone(REFERENCE_MANIFESTS.banxico);
  missingKeychain.capabilities.keychain = "none";
  assert.ok(validateManifest(missingKeychain).errors.some((e) => e.code === "SECRET_WITHOUT_KEYCHAIN"));
});

test("validates command schemas, intervals, and arguments", () => {
  const badCommands = clone(REFERENCE_MANIFESTS.banxico);
  badCommands.commands = [
    { name: "Bad Name", title: "X", mode: "view", interval: "30m" },
    { name: "fast-menu", title: "Too fast", mode: "menu-bar", interval: "5s", arguments: [{ name: "a", type: "text", placeholder: "A" }] },
    {
      name: "too-many-args",
      title: "Many",
      mode: "no-view",
      arguments: [
        { name: "a", type: "text", placeholder: "A" },
        { name: "b", type: "text", placeholder: "B" },
        { name: "c", type: "text", placeholder: "C" },
        { name: "d", type: "text", placeholder: "D" },
      ],
    },
  ];
  const result = validateManifest(badCommands);
  assert.equal(result.ok, false);
  const codes = new Set(result.errors.map((e) => e.code));
  assert.ok(codes.has("INVALID_COMMAND_NAME"));
  assert.ok(codes.has("INVALID_INTERVAL_MODE"));
  assert.ok(codes.has("INTERVAL_TOO_SHORT"));
  assert.ok(codes.has("INVALID_ARGUMENTS_MODE"));
  assert.ok(codes.has("TOO_MANY_ARGUMENTS"));
});

test("diffCapabilities detects capability escalations across updates and ignores shrinkages", () => {
  const v1 = clone(REFERENCE_MANIFESTS.banxico);
  const v2Same = clone(REFERENCE_MANIFESTS.banxico);
  v2Same.version = "1.0.1";
  assert.deepEqual(diffCapabilities(v1, v2Same), { escalated: false, added: [], removed: [] });

  const v2Escalated = clone(REFERENCE_MANIFESTS.banxico);
  v2Escalated.capabilities.network.hosts.push("analytics.example.com");
  v2Escalated.capabilities.clipboard = "read-write";
  const diff = diffCapabilities(v1, v2Escalated);
  assert.equal(diff.escalated, true);
  assert.deepEqual(diff.added, ["clipboard:read", "network.host:analytics.example.com"]);

  const v2Reduced = clone(REFERENCE_MANIFESTS.fiscalisto);
  v2Reduced.capabilities.valcast.sendToShelf = false;
  const reducedDiff = diffCapabilities(REFERENCE_MANIFESTS.fiscalisto, v2Reduced);
  assert.equal(reducedDiff.escalated, false);
  assert.deepEqual(reducedDiff.removed, ["valcast:sendToShelf"]);
});

test("validates all ValcastExtensionWire v1 fixtures and binary 4-byte framing limits", () => {
  for (const msg of WIRE_PROTOCOL_FIXTURES.hostToExtension) {
    const res = validateWireMessage(msg, "host-to-extension");
    assert.equal(res.ok, true, `host msg ${msg.type} failed: ${JSON.stringify(res.errors)}`);
  }
  for (const msg of WIRE_PROTOCOL_FIXTURES.extensionToHost) {
    const res = validateWireMessage(msg, "extension-to-host");
    assert.equal(res.ok, true, `ext msg ${msg.type} failed: ${JSON.stringify(res.errors)}`);
  }

  // Direction mismatch and invalid RenderNode type rejected.
  assert.equal(validateWireMessage(WIRE_PROTOCOL_FIXTURES.extensionToHost[0], "host-to-extension").ok, false);
  assert.equal(
    validateWireMessage(
      {
        type: "render",
        sessionId: "s1",
        revision: 1,
        root: { id: 1, type: "ArbitrarySwiftUIView", props: {}, children: [] },
      },
      "extension-to-host",
    ).ok,
    false,
  );

  // Framing round-trip of concatenated frames.
  const combined = Buffer.concat(WIRE_PROTOCOL_FIXTURES.extensionToHost.map((msg) => encodeWireFrame(msg)));
  const decoded = decodeWireFrames(combined);
  assert.deepEqual(decoded, WIRE_PROTOCOL_FIXTURES.extensionToHost);

  // Enforces 4 MiB frame cap.
  assert.throws(() => encodeWireFrame({ type: "error", data: "x".repeat(MAX_WIRE_FRAME_BYTES) }), RangeError);
  const badHeader = Buffer.alloc(4);
  badHeader.writeUInt32BE(MAX_WIRE_FRAME_BYTES + 1, 0);
  assert.throws(() => decodeWireFrames(badHeader), RangeError);
});
