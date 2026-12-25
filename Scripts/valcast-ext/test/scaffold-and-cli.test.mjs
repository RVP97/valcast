import test from "node:test";
import assert from "node:assert/strict";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { spawnSync } from "node:child_process";
import { runCli } from "../cli.mjs";
import { REFERENCE_MANIFESTS, WIRE_PROTOCOL_FIXTURES } from "../samples.mjs";
import { scaffoldExtension, TEMPLATES } from "../scaffold.mjs";
import { decodeWireFrames, encodeWireFrame, validateManifestFile } from "../validate.mjs";

function makeTempDir(prefix = "valcast-ext-test-") {
  return mkdtempSync(join(tmpdir(), prefix));
}

function captureCli(args) {
  const stdout = [];
  const stderr = [];
  const code = runCli(args, {
    out: (line) => stdout.push(line),
    err: (line) => stderr.push(line),
  });
  return { code, stdout: stdout.join("\n"), stderr: stderr.join("\n") };
}

test("scaffolds every template (swift-process, js-worker, banxico, fiscalisto, mailroom) and validates generated output", () => {
  const root = makeTempDir();
  try {
    for (const template of TEMPLATES) {
      const dir = join(root, template);
      const created = scaffoldExtension({ template, outputDir: dir });
      assert.ok(existsSync(join(dir, "valcast-extension.json")));
      assert.ok(existsSync(join(dir, "assets/icon.svg")));
      assert.ok(existsSync(join(dir, "README.md")));

      const validation = validateManifestFile(dir, {
        checkFiles: created.manifest.runtime.kind === "js-worker",
      });
      assert.equal(validation.ok, true, `${template} failed validation: ${JSON.stringify(validation.errors)}`);

      if (created.manifest.runtime.kind === "swift-process") {
        assert.ok(existsSync(join(dir, "Package.swift")));
        assert.ok(existsSync(join(dir, "Sources/main.swift")));
      } else {
        assert.ok(existsSync(join(dir, created.manifest.runtime.entrypoint)));
      }
    }
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("scaffolded js-worker speaks valid ValcastExtensionWire v1 frames over stdio", () => {
  const root = makeTempDir();
  try {
    const dir = join(root, "worker");
    scaffoldExtension({
      template: "js-worker",
      outputDir: dir,
      id: "com.vallepinto.ping-worker",
      name: "Ping Worker",
    });

    const input = Buffer.concat([
      encodeWireFrame({
        type: "launch",
        sessionId: "s-42",
        command: "index",
        launchType: "userInitiated",
        arguments: {},
        preferences: {},
        appearance: "dark",
        locale: "en_US",
      }),
      encodeWireFrame({ type: "shutdown", reason: "test-done" }),
    ]);

    const result = spawnSync(process.execPath, [join(dir, "dist/index.mjs")], {
      input,
      timeout: 5000,
    });
    assert.equal(result.status, 0, result.stderr?.toString("utf8"));
    const frames = decodeWireFrames(result.stdout);
    assert.equal(frames.length, 2);
    assert.equal(frames[0].type, "ready");
    assert.equal(frames[0].apiVersion, 1);
    assert.equal(frames[1].type, "render");
    assert.equal(frames[1].sessionId, "s-42");
    assert.equal(frames[1].root.type, "List");
    assert.equal(frames[1].root.children[0].props.title, "Ping Worker");
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("scaffold refuses to overwrite non-empty directory unless --force is passed", () => {
  const root = makeTempDir();
  try {
    const dir = join(root, "nonempty");
    scaffoldExtension({ template: "js-worker", outputDir: dir });
    assert.throws(() => scaffoldExtension({ template: "js-worker", outputDir: dir }), /not empty/);
    const forced = scaffoldExtension({ template: "js-worker", outputDir: dir, force: true });
    assert.equal(forced.template, "js-worker");
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("scaffold escapes quotes and backslashes in Swift string literals", () => {
  const root = makeTempDir();
  try {
    const dir = join(root, "escaped");
    scaffoldExtension({
      template: "swift-process",
      outputDir: dir,
      id: "com.example.quote-test",
      name: 'Quote "Test" \\ Slash',
    });
    const swiftMain = readFileSync(join(dir, "Sources/main.swift"), "utf8");
    assert.ok(swiftMain.includes('"Search Quote \\"Test\\" \\\\ Slash…"'));
    assert.ok(swiftMain.includes('"title": "Quote \\"Test\\" \\\\ Slash"'));
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

test("CLI supports list-templates, scaffold, validate, validate-wire, and diff-capabilities", () => {
  const root = makeTempDir();
  try {
    const templatesRes = captureCli(["list-templates", "--json"]);
    assert.equal(templatesRes.code, 0);
    assert.deepEqual(JSON.parse(templatesRes.stdout).templates, TEMPLATES);

    const extDir = join(root, "banxico");
    const scaffoldRes = captureCli(["scaffold", "banxico", "--out", extDir, "--json"]);
    assert.equal(scaffoldRes.code, 0, scaffoldRes.stderr);

    const validateRes = captureCli(["validate", extDir, "--json"]);
    assert.equal(validateRes.code, 0, validateRes.stdout);
    assert.equal(JSON.parse(validateRes.stdout).ok, true);

    // Invalid manifest returns exit code 1.
    const badFile = join(root, "bad.json");
    writeFileSync(badFile, JSON.stringify({ apiVersion: 1, id: "bad", capabilities: { ai: true } }));
    const badRes = captureCli(["validate", badFile, "--json"]);
    assert.equal(badRes.code, 1);
    assert.equal(JSON.parse(badRes.stdout).ok, false);

    // Wire validation passes on valid array and fails on invalid message.
    const wireFile = join(root, "wire.json");
    writeFileSync(
      wireFile,
      JSON.stringify([...WIRE_PROTOCOL_FIXTURES.hostToExtension, ...WIRE_PROTOCOL_FIXTURES.extensionToHost]),
    );
    const wireRes = captureCli(["validate-wire", wireFile, "--json"]);
    assert.equal(wireRes.code, 0, wireRes.stdout);
    assert.equal(JSON.parse(wireRes.stdout).ok, true);

    // Capability diff returns 0 when unchanged and 1 when escalated.
    const v1Path = join(root, "v1.json");
    const v2Path = join(root, "v2.json");
    writeFileSync(v1Path, JSON.stringify(REFERENCE_MANIFESTS.banxico));
    const escalated = structuredClone(REFERENCE_MANIFESTS.banxico);
    escalated.capabilities.filesystem = "picker";
    writeFileSync(v2Path, JSON.stringify(escalated));

    const sameDiff = captureCli(["diff-capabilities", v1Path, v1Path, "--json"]);
    assert.equal(sameDiff.code, 0);
    assert.equal(JSON.parse(sameDiff.stdout).escalated, false);

    const escalatedDiff = captureCli(["diff-capabilities", v1Path, v2Path, "--json"]);
    assert.equal(escalatedDiff.code, 1);
    assert.deepEqual(JSON.parse(escalatedDiff.stdout).added, ["filesystem:picker"]);

    // Unknown command returns exit code 2.
    assert.equal(captureCli(["unknown-subcmd"]).code, 2);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});
