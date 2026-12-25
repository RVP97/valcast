// Comprehensive node:test suite for the 3 first-party Valcast native extension examples:
//   node --test examples/extensions/test-examples.mjs

import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";

import {
  MAX_FRAME_BYTES,
  assertKeychainAllowed,
  assertNetworkAllowed,
  createCapabilityCheckedHost,
  decodeFrames,
  encodeFrame,
  readyEnvelope,
  validateManifest,
} from "./shared/wire-v1.mjs";
import { FiscalistoApiError, formatMxnCentavos, parseCfdiListResponse, parseSatStatusResponse } from "./fiscalisto-sat/src/client.mjs";
import { handleLaunch as fiscalistoLaunch } from "./fiscalisto-sat/src/index.mjs";
import { computeSatCheckDigit, validateRfc } from "./fiscalisto-sat/src/rfc.mjs";
import { MailroomApiError, classifyDomainHealth } from "./mailroom-pulse/src/client.mjs";
import { handleLaunch as mailroomLaunch } from "./mailroom-pulse/src/index.mjs";
import { handleLaunch as banxicoLaunch } from "./banxico-fx/src/index.mjs";
import {
  buildOfflineFallbackRates,
  convertForeignToMxnCentavos,
  convertMxnToForeignCentavos,
  divRoundHalfUp,
  formatCentavos,
  parseBanxicoDate,
  parseDecimalToScaledInt,
  parseSieResponse,
} from "./banxico-fx/src/sie.mjs";

const EXAMPLES_DIR = path.dirname(fileURLToPath(import.meta.url));
const EXTENSION_DIRS = ["fiscalisto-sat", "mailroom-pulse", "banxico-fx"];

function loadManifest(dirName) {
  const full = path.join(EXAMPLES_DIR, dirName, "valcast-extension.json");
  return JSON.parse(fs.readFileSync(full, "utf8"));
}

// ─── 1. Manifest Schema & Wire Protocol v1 ──────────────────────────

describe("Native Extension Manifests (apiVersion: 1) & Wire Protocol", () => {
  it("validates all 3 reference manifests, assets, entrypoints, and zero hardcoded secrets", () => {
    const seenIds = new Set();
    for (const dir of EXTENSION_DIRS) {
      const manifest = loadManifest(dir);
      const result = validateManifest(manifest);
      assert.deepEqual(result.errors, [], `${dir} manifest errors: ${result.errors.join("; ")}`);
      assert.equal(result.valid, true);
      assert.equal(seenIds.has(manifest.id), false, `duplicate id ${manifest.id}`);
      seenIds.add(manifest.id);

      // Verify entrypoint and SVG icon asset exist on disk.
      assert.equal(fs.existsSync(path.join(EXAMPLES_DIR, dir, manifest.runtime.entrypoint)), true);
      assert.equal(fs.existsSync(path.join(EXAMPLES_DIR, dir, manifest.icon.asset)), true);

      // Least-privilege invariants: shell disabled, local network blocked, notifications off.
      assert.equal(manifest.capabilities.shell, "none");
      assert.equal(manifest.capabilities.network.allowLocalNetwork, false);
      assert.equal(manifest.capabilities.notifications, false);
    }
  });

  it("rejects invalid manifests with secret leakage or missing keychain capability", () => {
    const bad = loadManifest("banxico-fx");
    bad.preferences[0].default = "hardcoded-secret-should-fail";
    bad.capabilities.keychain.keys = [];
    const res = validateManifest(bad);
    assert.equal(res.valid, false);
    assert.ok(res.errors.some((e) => e.includes("capabilities.keychain.keys")));
    assert.ok(res.errors.some((e) => e.includes("hardcoded default secret")));
  });

  it("frames and decodes ValcastExtensionWire v1 envelopes across split chunks and enforces 4 MiB cap", () => {
    const msg1 = readyEnvelope("1.0.0");
    const msg2 = { type: "complete", sessionId: "s1", hud: "Copied" };
    const wire = Buffer.concat([encodeFrame(msg1), encodeFrame(msg2)]);

    // Split mid-frame to simulate pipe chunking
    const partA = wire.subarray(0, 11);
    const partB = wire.subarray(11);
    const first = decodeFrames(partA);
    assert.equal(first.messages.length, 0);
    const second = decodeFrames(Buffer.concat([first.remainder, partB]));
    assert.deepEqual(second.messages, [msg1, msg2]);
    assert.equal(second.remainder.length, 0);

    // Reject oversized frame header
    const tooLarge = Buffer.alloc(8);
    tooLarge.writeUInt32BE(MAX_FRAME_BYTES + 1, 0);
    assert.throws(() => decodeFrames(tooLarge), RangeError);
  });

  it("enforces host allowlist, HTTPS, RFC1918 block, HTTP method, and Keychain scoping", () => {
    const banxicoCaps = loadManifest("banxico-fx").capabilities;
    assert.doesNotThrow(() =>
      assertNetworkAllowed(banxicoCaps, "https://www.banxico.org.mx/SieAPIRest/service/v1/series/SF43718/datos/oportuno", "GET"),
    );
    assert.throws(() => assertNetworkAllowed(banxicoCaps, "http://www.banxico.org.mx/", "GET"), /only https/);
    assert.throws(() => assertNetworkAllowed(banxicoCaps, "https://evil.example.com/", "GET"), /not in manifest/);
    assert.throws(() => assertNetworkAllowed(banxicoCaps, "https://127.0.0.1/admin", "GET"), /Local network host/);
    assert.throws(() => assertNetworkAllowed(banxicoCaps, "https://www.banxico.org.mx/", "POST"), /HTTP method/);
    assert.throws(() => assertKeychainAllowed(banxicoCaps, "other_secret"), /not declared/);
  });
});

// ─── 2. Fiscalisto SAT Extension ────────────────────────────────────

describe("examples/extensions/fiscalisto-sat", () => {
  it("validates official Mexican Persona Moral, Persona Física, and generic SAT RFCs + check digits", () => {
    // Official verified RFCs: SAT, classic SAT spec Persona Física, UNAM
    const sat = validateRfc("sat970701nn3");
    assert.equal(sat.valid, true);
    assert.equal(sat.kind, "persona_moral");
    assert.equal(sat.rfc, "SAT970701NN3");
    assert.equal(sat.checkDigit, "3");

    const pf = validateRfc("GODE-561231-GR8");
    assert.equal(pf.valid, true);
    assert.equal(pf.kind, "persona_fisica");
    assert.equal(pf.rfc, "GODE561231GR8");
    assert.equal(pf.checkDigit, "8");

    const unam = validateRfc("UNA2907227Y5");
    assert.equal(unam.valid, true);
    assert.equal(unam.kind, "persona_moral");

    // Generic SAT RFCs
    const genMx = validateRfc("XAXX010101000");
    assert.equal(genMx.valid, true);
    assert.equal(genMx.kind, "generic");

    const genExt = validateRfc("XEXX010101000");
    assert.equal(genExt.valid, true);
    assert.equal(genExt.kind, "generic");

    // Dynamically verify check-digit edge cases ('0' and 'A')
    const basePrefix = "VECJ880326";
    let sawZero = false;
    let sawAlpha = false;
    for (const h1 of "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ") {
      for (const h2 of "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ") {
        const d = computeSatCheckDigit(`${basePrefix}${h1}${h2}`);
        if (d === "0" && !sawZero) {
          assert.equal(validateRfc(`${basePrefix}${h1}${h2}0`).valid, true);
          sawZero = true;
        }
        if (d === "A" && !sawAlpha) {
          assert.equal(validateRfc(`${basePrefix}${h1}${h2}A`).valid, true);
          sawAlpha = true;
        }
        if (sawZero && sawAlpha) break;
      }
      if (sawZero && sawAlpha) break;
    }
    assert.equal(sawZero && sawAlpha, true);

    // Reject bad check digit, invalid calendar dates (Feb 30 & non-leap Feb 29), and wrong length
    const badDigit = validateRfc("SAT970701NN9");
    assert.equal(badDigit.valid, false);
    assert.equal(badDigit.expectedCheckDigit, "3");
    assert.match(badDigit.reason, /Invalid SAT check digit/);

    assert.equal(validateRfc("GODE560230GR8").valid, false);
    assert.equal(validateRfc("GODE230229GR8").valid, false); // 2023 not leap year
    assert.equal(validateRfc("SHORT123").valid, false);
  });

  it("queries mocked Fiscalisto /v1 API, renders SAT status & CFDI views, and handles typed errors", async () => {
    const manifest = loadManifest("fiscalisto-sat");
    const copied = [];
    const host = createCapabilityCheckedHost(manifest, {
      async keychainGet() {
        return "fisc_test_token";
      },
      async clipboardCopy(text) {
        copied.push(text);
      },
      async httpFetch(url) {
        if (url.includes("/v1/status")) {
          return {
            status: 200,
            body: JSON.stringify({
              rfc: "SAT970701NN3",
              legalName: "Servicio de Administración Tributaria",
              opinion32d: { status: "positiva", checkedAt: "2026-12-20" },
              efos69bStatus: "clean",
              efirma: { daysRemaining: 142, expiresAt: "2027-05-16" },
              satSync: { pendingCfdiCount: 2, unreconciledCount: 5, lastSyncedAt: "2026-12-25T20:00:00Z" },
            }),
          };
        }
        if (url.includes("/v1/cfdi")) {
          return {
            status: 200,
            body: JSON.stringify({
              items: [
                {
                  uuid: "123e4567-e89b-12d3-a456-426614174000",
                  direction: "recibido",
                  issuerRfc: "UNA2907227Y5",
                  issuerName: "UNAM",
                  issuedAt: "2026-12-15",
                  subtotalCentavos: 100000,
                  ivaCentavos: 16000,
                  retencionesCentavos: 0,
                  totalCentavos: 116000,
                  satState: "vigente",
                  reconciled: false,
                  pdfPath: "/tmp/factura.pdf",
                  xmlPath: "/tmp/factura.xml",
                },
              ],
            }),
          };
        }
        return { status: 404, body: "{}" };
      },
    });

    // Offline validate-rfc no-view command
    const rfcRes = await fiscalistoLaunch(
      { sessionId: "s-rfc", command: "validate-rfc", arguments: { rfc: "SAT970701NN3" } },
      host,
    );
    assert.equal(rfcRes.type, "complete");
    assert.match(rfcRes.hud, /Valid RFC · Persona Moral/);
    assert.deepEqual(copied, ["SAT970701NN3"]);

    // SAT status view
    const statusRes = await fiscalistoLaunch(
      { sessionId: "s-sat", command: "sat-status", arguments: { rfc: "SAT970701NN3" } },
      host,
    );
    assert.equal(statusRes.type, "render");
    assert.equal(statusRes.root.type, "List");
    assert.equal(statusRes.root.children[0].children.length, 4);

    // CFDI search view with QuickLook + SendToShelf actions
    const cfdiRes = await fiscalistoLaunch(
      { sessionId: "s-cfdi", command: "search-cfdi", arguments: { query: "UNAM" } },
      host,
    );
    assert.equal(cfdiRes.type, "render");
    const item = cfdiRes.root.children[0].children[0];
    assert.equal(item.props.accessories[0].text, "$1,160.00 MXN");
    const actionTypes = item.children[1].children.map((a) => a.type);
    assert.ok(actionTypes.includes("Action.QuickLook"));
    assert.ok(actionTypes.includes("Action.SendToShelf"));
    assert.equal(formatMxnCentavos(-123456), "-$1,234.56 MXN");

    // Typed error handling (401 + malformed payload)
    const unauthorizedHost = createCapabilityCheckedHost(manifest, {
      async keychainGet() {
        return "bad_token";
      },
      async clipboardCopy() {},
      async httpFetch() {
        return { status: 401, body: "{}" };
      },
    });
    const errRes = await fiscalistoLaunch(
      { sessionId: "s-401", command: "sat-status", arguments: {} },
      unauthorizedHost,
    );
    assert.equal(errRes.type, "error");
    assert.match(errRes.message, /401/);
    assert.throws(() => parseSatStatusResponse({}), FiscalistoApiError);
    assert.throws(() => parseCfdiListResponse({}), FiscalistoApiError);
  });
});

// ─── 3. Mailroom Pulse Extension ────────────────────────────────────

describe("examples/extensions/mailroom-pulse", () => {
  it("classifies domain deliverability grades and renders domain-pulse, queue-pulse, and health-ticker", async () => {
    assert.equal(
      classifyDomainHealth({
        dkimValid: true,
        spfValid: true,
        dmarcValid: true,
        bounceRatePct: 0.4,
        complaintRatePct: 0.01,
        autoPaused: false,
      }).grade,
      "healthy",
    );
    assert.equal(
      classifyDomainHealth({
        dkimValid: true,
        spfValid: true,
        dmarcValid: false,
        bounceRatePct: 2.4,
        complaintRatePct: 0.02,
        autoPaused: false,
      }).grade,
      "degraded",
    );
    assert.equal(
      classifyDomainHealth({
        dkimValid: false,
        spfValid: true,
        dmarcValid: true,
        bounceRatePct: 0.2,
        complaintRatePct: 0.12,
        autoPaused: true,
      }).grade,
      "critical",
    );

    const manifest = loadManifest("mailroom-pulse");
    const host = createCapabilityCheckedHost(manifest, {
      async keychainGet() {
        return "mr_test_token";
      },
      async clipboardCopy() {},
      async httpFetch(url) {
        if (url.endsWith("/domains")) {
          return {
            status: 200,
            body: JSON.stringify({
              domains: [
                {
                  domain: "mail.fiscalisto.mx",
                  verified: true,
                  dns: { spf: true, dkim: true, dmarc: true },
                  metrics: { bounceRatePct: 0.35, complaintRatePct: 0.01, sent24h: 12450 },
                  warmupStage: "steady",
                  autoPaused: false,
                },
                {
                  domain: "promo.example.com",
                  verified: true,
                  dns: { spf: true, dkim: true, dmarc: false },
                  metrics: { bounceRatePct: 5.4, complaintRatePct: 0.14, sent24h: 840 },
                  warmupStage: "day-4",
                  autoPaused: true,
                },
              ],
            }),
          };
        }
        if (url.endsWith("/queues/pulse")) {
          return {
            status: 200,
            body: JSON.stringify({
              sampledAt: "2026-12-25T21:00:00Z",
              queues: [
                {
                  name: "transactional-mx",
                  lane: "transactional",
                  queued: 12,
                  deferred: 0,
                  delivered1h: 4810,
                  bounced1h: 3,
                  p95LatencyMs: 380,
                  paused: false,
                },
                {
                  name: "broadcast-promo",
                  lane: "marketing",
                  queued: 640,
                  deferred: 95,
                  delivered1h: 210,
                  bounced1h: 18,
                  p95LatencyMs: 6200,
                  paused: true,
                  pauseReason: "Bounce threshold exceeded",
                },
              ],
            }),
          };
        }
        return { status: 404, body: "{}" };
      },
    });

    const domainView = await mailroomLaunch({ sessionId: "m1", command: "domain-pulse" }, host);
    assert.equal(domainView.type, "render");
    assert.equal(domainView.root.children.length, 2); // Needs Attention + Healthy
    assert.match(domainView.root.children[0].props.title, /Needs Attention \(1\)/);

    const queueView = await mailroomLaunch({ sessionId: "m2", command: "queue-pulse" }, host);
    assert.equal(queueView.type, "render");
    assert.equal(queueView.root.children[0].children[1].props.accessories[0].text, "PAUSED");

    const ticker = await mailroomLaunch({ sessionId: "m3", command: "health-ticker" }, host);
    assert.equal(ticker.type, "render");
    assert.equal(ticker.root.type, "MenuBarExtra");
    assert.equal(ticker.root.props.title, "Mailroom !2"); // 1 critical domain + 1 paused queue

    // Missing token returns recoverable error envelope
    const noTokenHost = createCapabilityCheckedHost(manifest, {
      async keychainGet() {
        return "";
      },
      async clipboardCopy() {},
      async httpFetch() {
        throw new Error("should not call fetch");
      },
    });
    const errRes = await mailroomLaunch({ sessionId: "m4", command: "domain-pulse" }, noTokenHost);
    assert.equal(errRes.type, "error");
    assert.match(errRes.message, /not configured/);
    assert.equal(new MailroomApiError("RATE_LIMITED", "429", { status: 429 }).code, "RATE_LIMITED");
  });
});

// ─── 4. Banxico FX & UDI Extension ──────────────────────────────────

describe("examples/extensions/banxico-fx", () => {
  it("performs exact BigInt integer/centavo conversions with half-up rounding and zero float drift", () => {
    // 1 USD = 17.4215 MXN (17_421_500 micros)
    const fixRate = parseDecimalToScaledInt("17.4215", 6);
    assert.equal(fixRate, 17_421_500n);

    // 100.00 USD * 17.4215 = $1,742.15 MXN exactly
    assert.equal(convertForeignToMxnCentavos("100", fixRate), 174_215n);
    assert.equal(formatCentavos(convertForeignToMxnCentavos("100", fixRate), "MXN"), "$1,742.15 MXN");

    // 1,500.00 USD * 17.4215 = $26,132.25 MXN exactly
    assert.equal(convertForeignToMxnCentavos("1500", fixRate), 2_613_225n);

    // Half-up tie check: 1.00 USD * 17.4250 -> 17.425 -> rounds up to 17.43 (1743 centavos)
    assert.equal(convertForeignToMxnCentavos("1", parseDecimalToScaledInt("17.4250", 6)), 1743n);
    assert.equal(divRoundHalfUp(5n, 2n), 3n);
    assert.equal(divRoundHalfUp(-5n, 2n), -3n);

    // Large corporate amount: $10,000,000.01 USD * 17.4215 -> exact centavos without IEEE-754 drift
    const largeMxn = convertForeignToMxnCentavos("10000000.01", fixRate);
    assert.equal(largeMxn, 17_421_500_017n);
    assert.equal(formatCentavos(largeMxn, "MXN"), "$174,215,000.17 MXN");

    // Inverse: 1,742.15 MXN / 17.4215 = US$100.00 USD
    assert.equal(convertMxnToForeignCentavos("1742.15", fixRate), 10_000n);
    assert.equal(formatCentavos(10_000n, "USD"), "US$100.00 USD");

    // 6-decimal UDI conversion: 500 UDI * 8.314521 = $4,157.2605 -> $4,157.26 MXN
    const udiRate = parseDecimalToScaledInt("8.314521", 6);
    assert.equal(convertForeignToMxnCentavos("500", udiRate), 415_726n);
  });

  it("parses Banxico SIE responses with N/E sentinels, DD/MM/YYYY dates, and offline fallback", async () => {
    assert.equal(parseBanxicoDate("25/12/2026"), "2026-12-25");
    assert.equal(parseBanxicoDate("bad"), null);

    const siePayload = {
      bmx: {
        series: [
          {
            idSerie: "SF43718",
            titulo: "Tipo de cambio Pesos por dólar E.U.A. FIX",
            datos: [
              { fecha: "24/12/2026", dato: "17.4215" },
              { fecha: "25/12/2026", dato: "N/E" }, // Holiday sentinel should fall back to 24/12/2026
            ],
          },
          {
            idSerie: "SP68257",
            titulo: "Valor de UDIS",
            datos: [{ fecha: "25/12/2026", dato: "8.314521" }],
          },
        ],
      },
    };

    const parsed = parseSieResponse(siePayload);
    assert.equal(parsed[0].id, "SF43718");
    assert.equal(parsed[0].date, "2026-12-24");
    assert.equal(parsed[0].formattedRate, "17.4215 MXN");
    assert.equal(parsed[1].id, "SP68257");
    assert.equal(parsed[1].formattedRate, "8.314521 MXN");

    // Live command tests (`rates` with amount, `copy-fix`, `menu-ticker`)
    const manifest = loadManifest("banxico-fx");
    const copied = [];
    const liveHost = createCapabilityCheckedHost(manifest, {
      async keychainGet() {
        return "sie_test_token";
      },
      async clipboardCopy(text) {
        copied.push(text);
      },
      async httpFetch(url, options) {
        assert.equal(options.headers["Bmx-Token"], "sie_test_token");
        assert.ok(url.includes("www.banxico.org.mx/SieAPIRest/service/v1/series/"));
        return { status: 200, body: JSON.stringify(siePayload) };
      },
    });

    const ratesView = await banxicoLaunch(
      { sessionId: "b1", command: "rates", arguments: { amount: "1500" } },
      liveHost,
    );
    assert.equal(ratesView.type, "render");
    assert.equal(ratesView.root.children.length, 2); // Conversion section + Series section
    assert.match(ratesView.root.children[0].children[0].props.title, /\$26,132\.25 MXN/);

    const copyRes = await banxicoLaunch({ sessionId: "b2", command: "copy-fix" }, liveHost);
    assert.equal(copyRes.type, "complete");
    assert.equal(copyRes.hud, "Copied FIX: 17.4215 MXN");
    assert.deepEqual(copied, ["17.4215 MXN"]);

    const tickerRes = await banxicoLaunch({ sessionId: "b3", command: "menu-ticker" }, liveHost);
    assert.equal(tickerRes.root.props.title, "17.4215 FIX");

    // Offline fallback with cached snapshot & without cache
    const offlineHost = createCapabilityCheckedHost(manifest, {
      async keychainGet() {
        return "sie_test_token";
      },
      async clipboardCopy() {},
      async httpFetch() {
        throw new Error("network down");
      },
    });
    const offlineCached = await banxicoLaunch(
      { sessionId: "b4", command: "rates", arguments: { amount: "100" } },
      offlineHost,
      { cachedSnapshot: { cachedAt: "2026-12-24 12:00", series: parsed } },
    );
    assert.equal(offlineCached.type, "render");
    assert.match(offlineCached.root.children[1].props.title, /Offline fallback · showing cached Banxico rates/);

    const emptyFallback = buildOfflineFallbackRates(null);
    assert.equal(emptyFallback.source, "offline-unavailable");
    assert.equal(emptyFallback.series[0].formattedRate, "Offline (N/E)");
  });
});
