// Tests for Valcast's repository verification and generator scripts under Scripts/.
// Runs directly under Node's built-in test runner:
//   node --test Scripts/test-repo-scripts.mjs

import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

function runNode(scriptRelPath, args = []) {
  return execFileSync(process.execPath, [path.join(ROOT, scriptRelPath), ...args], {
    cwd: ROOT,
    encoding: "utf8",
    stdio: ["ignore", "pipe", "pipe"],
  });
}

function runNodeExpectFail(scriptRelPath, args = []) {
  try {
    runNode(scriptRelPath, args);
    assert.fail(`Expected ${scriptRelPath} to exit non-zero`);
  } catch (error) {
    assert.notEqual(error.status, 0);
    return { status: error.status, stdout: String(error.stdout ?? ""), stderr: String(error.stderr ?? "") };
  }
}

describe("Scripts/check-localizations.js & Scripts/check-settings-search.js", () => {
  it("passes check-localizations.js cleanly on shipped xcstrings catalogs", () => {
    const out = runNode("Scripts/check-localizations.js");
    assert.equal(out.trim(), "");
  });

  it("passes check-settings-search.js cleanly on Settings anchors and catalog", () => {
    const out = runNode("Scripts/check-settings-search.js");
    assert.equal(out.trim(), "");
  });

  it("enforces AGENTS.md Model/ purity invariant (no AppKit, SwiftUI, or Cocoa imports)", () => {
    const featuresDir = path.join(ROOT, "Valcast/Features");
    const offenders = [];
    for (const feature of fs.readdirSync(featuresDir, { withFileTypes: true })) {
      if (!feature.isDirectory()) continue;
      const modelDir = path.join(featuresDir, feature.name, "Model");
      if (!fs.existsSync(modelDir)) continue;
      for (const entry of fs.readdirSync(modelDir, { withFileTypes: true })) {
        if (!entry.isFile() || !entry.name.endsWith(".swift")) continue;
        const full = path.join(modelDir, entry.name);
        const content = fs.readFileSync(full, "utf8");
        if (/^\s*import\s+(AppKit|SwiftUI|Cocoa)\b/m.test(content)) {
          offenders.push(path.relative(ROOT, full));
        }
      }
    }
    assert.deepEqual(offenders, []);
  });
});

describe("Scripts/gen-countries.js & Scripts/gen-currencies.js validation guards", () => {
  it("rejects truncated zone.tab inputs in gen-countries.js before touching generated Swift", () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "valcast-gen-countries-"));
    try {
      const zoneTab = path.join(tmp, "zone.tab");
      const cldr = path.join(tmp, "territories.json");
      fs.writeFileSync(zoneTab, "MX\t+1924-09909\tAmerica/Mexico_City\nUS\t+404251-0740023\tAmerica/New_York\n");
      fs.writeFileSync(
        cldr,
        JSON.stringify({ main: { en: { localeDisplayNames: { territories: { MX: "Mexico", US: "United States" } } } } }),
      );
      const res = runNodeExpectFail("Scripts/gen-countries.js", [zoneTab, cldr]);
      assert.match(res.stderr, /suspiciously few countries/i);
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });

  it("rejects malformed zone.tab rows in gen-countries.js", () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "valcast-gen-countries-bad-"));
    try {
      const zoneTab = path.join(tmp, "zone.tab");
      const cldr = path.join(tmp, "territories.json");
      fs.writeFileSync(zoneTab, "INVALID_ROW_WITHOUT_TABS\n");
      fs.writeFileSync(cldr, JSON.stringify({ main: { en: { localeDisplayNames: { territories: {} } } } }));
      const res = runNodeExpectFail("Scripts/gen-countries.js", [zoneTab, cldr]);
      assert.match(res.stderr, /unexpected zone\.tab row/i);
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });

  it("rejects failed rate feed payloads in gen-currencies.js before touching generated Swift", () => {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "valcast-gen-currencies-"));
    try {
      const rates = path.join(tmp, "rates.json");
      const names = path.join(tmp, "currencies.json");
      const data = path.join(tmp, "currencyData.json");
      fs.writeFileSync(rates, JSON.stringify({ success: false, error: { code: 101 } }));
      fs.writeFileSync(names, JSON.stringify({ main: { en: { numbers: { currencies: {} } } } }));
      fs.writeFileSync(data, JSON.stringify({ supplemental: { currencyData: { region: {} } } }));
      const res = runNodeExpectFail("Scripts/gen-currencies.js", [rates, names, data]);
      assert.match(res.stderr, /rate feed reported failure/i);
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true });
    }
  });

  it("verifies committed generated Swift datasets exist and include core entries", () => {
    const countriesSwift = fs.readFileSync(
      path.join(ROOT, "Valcast/Features/Calculator/Model/CountryZoneData.generated.swift"),
      "utf8",
    );
    assert.match(countriesSwift, /"mexico": "America\/Mexico_City"/);
    assert.match(countriesSwift, /"japan": "Asia\/Tokyo"/);

    const currenciesSwift = fs.readFileSync(
      path.join(ROOT, "Valcast/Features/Calculator/Model/CurrencyData.generated.swift"),
      "utf8",
    );
    assert.match(currenciesSwift, /\("MXN", "Mexican Peso"\)/);
    assert.match(currenciesSwift, /\("USD", "US Dollar"\)/);

    const emojiSwift = fs.readFileSync(
      path.join(ROOT, "Valcast/Features/Emoji/Model/EmojiData.generated.swift"),
      "utf8",
    );
    assert.ok(emojiSwift.length > 50_000, "EmojiData.generated.swift should contain the full dataset");
  });
});
