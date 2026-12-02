// Measures how much of the Raycast Store the embedded runtime runs. Fetches the store's most
// downloaded extensions, then checks every command three ways: its imports resolve, the
// `@raycast/api` members it references exist in the shim, and (for view and menu-bar commands)
// it renders a first frame without throwing. See docs/features/extensions.md#store-compatibility.
//
//   node Scripts/raycast-runtime/compat.mjs [--top 200] [--jobs 6] [--settle 2500]
//                                           [--out docs/extension-compat.json] [--no-sandbox]
//
// Third-party code runs here, so every worker is fenced in: a fake HOME, no process launches,
// no signals, no Apple events, and writes only inside the scratch directory. That runs under
// sandbox-exec as well as in the host stubs below. No-view commands are loaded but never invoked,
// since invoking one is the action itself (quitting apps, emptying the Trash…).

import { spawn } from "node:child_process";
import { createHash } from "node:crypto";
import * as fs from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, "../..");
const SEARCH = "https://www.raycast.com/frontend_api/extensions/search";
const UNAVAILABLE_SERVICES = new Set(["AI", "BrowserExtension", "WindowManagement"]);
// Enum-like namespaces: a missing member is `undefined`, which renders a blank icon or colour.
const COSMETIC_NAMESPACES = new Set(["Icon", "Color"]);
const PLACEHOLDER = "valcast-compat-placeholder";
// A bundled HTTP client names `net` or `http2` without reaching them, so a reference alone is a note.
const STATUS_GAPS = new Set(["api", "unavailable", "module"]);

function option(name, fallback) {
  const index = process.argv.indexOf(`--${name}`);
  return index > 0 ? process.argv[index + 1] : fallback;
}


// ─── Survey (the orchestrator) ─────────────────────────────────────

async function runSurvey() {
  const top = Number(option("top", 200));
  const jobs = Number(option("jobs", 6));
  const settle = Number(option("settle", 2500));
  const out = resolve(repo, option("out", "docs/extension-compat.json"));
  const scratch = fs.realpathSync(fs.mkdtempSync(join(option("scratch", tmpdir()), "valcast-compat-")));
  const sandboxed = !process.argv.includes("--no-sandbox");

  const catalog = await fetchCatalog();
  const chosen = catalog
    .filter((entry) => entry.download_url && (entry.status ?? "active") === "active")
    .sort((a, b) => (b.download_count ?? 0) - (a.download_count ?? 0))
    .slice(0, top);
  console.log(`store: ${catalog.length} extensions; surveying the top ${chosen.length} by downloads`);

  const results = new Array(chosen.length);
  let next = 0;
  let done = 0;
  async function lane() {
    while (next < chosen.length) {
      const index = next++;
      results[index] = await surveyOne(chosen[index], index + 1, { scratch, settle, sandboxed });
      done++;
      const r = results[index];
      console.log(`[${done}/${chosen.length}] ${r.status.padEnd(7)} ${r.name} ${r.reason ? `— ${r.reason}` : ""}`);
    }
  }
  await Promise.all(Array.from({ length: jobs }, lane));

  const report = summarize(results, { top, settle, sandboxed, catalogSize: catalog.length });
  fs.writeFileSync(out, JSON.stringify(report, null, 2) + "\n");
  fs.rmSync(scratch, { recursive: true, force: true });
  console.log(`\n${JSON.stringify(report.summary, null, 2)}\nwrote ${out}`);
}

async function fetchCatalog() {
  const all = [];
  for (let page = 1; ; page++) {
    const url = `${SEARCH}?q=&platform=macOS&per_page=100&page=${page}`;
    const response = await fetch(url, { headers: { accept: "application/json" } });
    if (!response.ok) throw new Error(`${url}: HTTP ${response.status}`);
    const body = await response.json();
    all.push(...body.data);
    if (body.data.length === 0 || all.length >= body.total_results) break;
  }
  const unique = new Map(all.map((entry) => [entry.id, entry]));
  return [...unique.values()];
}

async function surveyOne(entry, rank, { scratch, settle, sandboxed }) {
  const base = {
    rank,
    name: entry.name,
    title: entry.title,
    author: entry.author?.handle ?? entry.author?.name ?? "",
    downloads: entry.download_count ?? 0,
    commitSHA: entry.commit_sha ?? null,
  };
  const root = join(scratch, "ext", entry.name);
  try {
    const dir = await download(entry, root);
    const manifest = JSON.parse(fs.readFileSync(join(dir, "package.json"), "utf8"));
    const commandCount = (manifest.commands ?? []).length;
    const reportFile = join(scratch, `${entry.name}.result.json`);
    const budget = 20_000 + commandCount * (settle + 4000);
    const exit = await runWorkerProcess([dir, reportFile, String(settle)], { scratch, sandboxed, budget });
    if (!fs.existsSync(reportFile)) {
      const stderr = fs.readFileSync(`${reportFile}.log`, "utf8").trim().split("\n");
      const line = stderr.find((l) => /Error|error:/.test(l)) ?? stderr.at(-1) ?? "";
      return { ...base, status: "fail", reason: `worker ${exit}: ${line.slice(0, 200)}`, commands: [] };
    }
    const commands = JSON.parse(fs.readFileSync(reportFile, "utf8"));
    for (const missed of (manifest.commands ?? []).slice(commands.length)) {
      const mode = missed.mode ?? "view";
      commands.push({
        name: missed.name, mode, check: mode === "no-view" ? "load" : "render", status: "fail",
        reason: `worker ${exit} before this command finished`, gaps: [],
      });
    }
    return { ...base, ...rollUp(commands), commands };
  } catch (error) {
    return { ...base, status: "fail", reason: `could not install: ${error.message}`, commands: [] };
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
}

async function download(entry, root) {
  fs.mkdirSync(root, { recursive: true });
  const zip = join(root, "bundle.zip");
  const response = await fetch(entry.download_url);
  if (!response.ok) throw new Error(`download HTTP ${response.status}`);
  fs.writeFileSync(zip, Buffer.from(await response.arrayBuffer()));
  const unpacked = join(root, "x");
  await run("/usr/bin/unzip", ["-q", "-o", zip, "-d", unpacked]);
  // Store zips wrap the extension in a folder named after it; tolerate one without.
  const inner = fs.readdirSync(unpacked).filter((name) => !name.startsWith("__MACOSX"));
  const dir = inner.length === 1 && fs.statSync(join(unpacked, inner[0])).isDirectory()
    ? join(unpacked, inner[0])
    : unpacked;
  if (!fs.existsSync(join(dir, "package.json"))) throw new Error("no package.json in the bundle");
  return dir;
}

function run(command, args) {
  return new Promise((done, fail) => {
    const child = spawn(command, args, { stdio: "ignore" });
    child.on("error", fail);
    child.on("close", (status) => (status === 0 ? done() : fail(new Error(`${command} exited ${status}`))));
  });
}

function sandboxProfile(scratch) {
  return `(version 1)
(allow default)
(deny process-exec (require-not (literal "${fs.realpathSync(process.execPath)}")))
(deny signal (target others))
(deny appleevent-send)
(deny file-write* (require-not (require-any (subpath "${scratch}") (subpath "/dev"))))
`;
}

function runWorkerProcess(args, { scratch, sandboxed, budget }) {
  const node = fs.realpathSync(process.execPath);
  const workerArgs = [fileURLToPath(import.meta.url), "--worker", ...args];
  const [command, argv] = sandboxed
    ? ["/usr/bin/sandbox-exec", ["-p", sandboxProfile(scratch), node, ...workerArgs]]
    : [node, workerArgs];
  fs.mkdirSync(join(scratch, "tmp"), { recursive: true });
  return new Promise((done) => {
    const log = fs.openSync(`${args[1]}.log`, "w");
    const child = spawn(command, argv, {
      stdio: ["ignore", "ignore", log],
      env: { PATH: "/usr/bin:/bin", HOME: join(scratch, "home"), TMPDIR: join(scratch, "tmp") + sep },
    });
    const timer = setTimeout(() => child.kill("SIGKILL"), budget);
    child.on("close", (status, signal) => {
      clearTimeout(timer);
      fs.closeSync(log);
      done(signal ? `killed (${signal}) after ${Math.round(budget / 1000)}s` : `exited ${status}`);
    });
  });
}

function rollUp(commands) {
  if (!commands.length) return { status: "fail", reason: "no commands (AI tools only, not surfaced)" };
  const counts = { pass: 0, partial: 0, fail: 0 };
  for (const command of commands) counts[command.status]++;
  const status = counts.fail === commands.length && commands.length
    ? "fail"
    : counts.pass === commands.length
      ? "pass"
      : "partial";
  const reasons = [...new Set(commands.filter((c) => c.status !== "pass").map((c) => c.reason))];
  return { status, reason: reasons.slice(0, 2).join("; ") || undefined };
}

function summarize(results, { top, settle, sandboxed, catalogSize }) {
  const commands = results.flatMap((r) => r.commands.map((c) => ({ ...c, extension: r })));
  const tally = (list, key) =>
    Object.fromEntries(["pass", "partial", "fail"].map((s) => [s, list.filter((x) => x[key] === s).length]));
  const rendered = commands.filter((c) => c.check === "render");
  const weighted = (status) => results.filter((r) => r.status === status).reduce((n, r) => n + r.downloads, 0);
  const allDownloads = results.reduce((n, r) => n + r.downloads, 0) || 1;

  const gaps = new Map();
  for (const command of commands) {
    for (const gap of command.gaps ?? []) {
      const entry = gaps.get(gap.key) ?? { api: gap.key, kind: gap.kind, commands: 0, extensions: new Map() };
      entry.commands++;
      entry.extensions.set(command.extension.name, command.extension.downloads);
      gaps.set(gap.key, entry);
    }
  }
  const missing = [...gaps.values()]
    .map((g) => ({
      api: g.api,
      kind: g.kind,
      commands: g.commands,
      extensions: g.extensions.size,
      downloads: [...g.extensions.values()].reduce((a, b) => a + b, 0),
      examples: [...g.extensions.keys()].slice(0, 5),
    }))
    .filter((g) => !["cosmetic", "builtin", "lazy-module"].includes(g.kind))
    .sort((a, b) => b.downloads - a.downloads || b.commands - a.commands);

  return {
    generatedAt: new Date().toISOString(),
    method: {
      source: `${SEARCH} (full macOS catalog, ${catalogSize} entries), ranked by download_count`,
      top,
      engine: "Node vm context running Tinycast/Resources/RaycastRuntime.generated.js through Scripts/raycast-runtime/test.mjs's host (V8, not JavaScriptCore)",
      settleMs: settle,
      sandbox: sandboxed
        ? "sandbox-exec: no process launch, no signals, no Apple events, writes only to scratch; fake HOME; host denies proc.* and out-of-scratch fs writes"
        : "host stubs only (run with --no-sandbox)",
      checks: {
        render: "view and menu-bar commands: mounted with manifest-default preferences (required ones filled with a placeholder); pass = a first frame with no failure",
        load: "no-view commands: the bundle is evaluated (every top-level require runs) but the command is never invoked",
        static: "every command: require() targets resolve, and the @raycast/api members it references exist in the shim",
      },
      statuses: {
        pass: "loads, references nothing missing, and (render) produced a first frame without throwing",
        partial: "loads and renders, but references a missing or unavailable API, or threw after rendering",
        fail: "did not load, no first frame, or a failure before one",
      },
      notStatus: {
        "lazy-module": "an unresolved require() in a bundle that still loaded or rendered (optional deps behind a try)",
        environment: "ENOENT, sandbox denials and missing CLIs: the harness machine is empty, not the runtime short",
        setup: "failures after a first frame in a command that needs credentials or sign-in pass with a note",
      },
    },
    summary: {
      extensions: { total: results.length, ...tally(results, "status") },
      commands: { total: commands.length, ...tally(commands, "status") },
      renderedCommands: { total: rendered.length, ...tally(rendered, "status") },
      downloadWeighted: {
        pass: +(weighted("pass") / allDownloads).toFixed(3),
        partial: +(weighted("partial") / allDownloads).toFixed(3),
        fail: +(weighted("fail") / allDownloads).toFixed(3),
      },
      needsSetupFailures: commands.filter((c) => c.status === "fail" && c.needsSetup).length,
    },
    topMissing: missing.slice(0, 10),
    missing,
    extensions: results.map(({ commands: list, ...rest }) => ({
      ...rest,
      commands: list.map(({ name, mode, check, status, reason, needsSetup, renders, gaps: found }) => ({
        name, mode, check, status,
        ...(reason ? { reason } : {}),
        ...(needsSetup ? { needsSetup } : {}),
        ...(renders !== undefined ? { renders } : {}),
        ...(found?.length ? { gaps: found.map((g) => g.key) } : {}),
      })),
    })),
  };
}

// ─── Worker (one extension, inside the sandbox) ────────────────────

async function runWorker(dir, reportFile, settle) {
  const { createHarness, bootConfig, preferenceDefault } = await import("./test.mjs");
  const scratch = dirname(reportFile);
  const home = join(scratch, "home");
  const support = join(scratch, "support", createHash("sha1").update(dir).digest("hex").slice(0, 8));
  fs.mkdirSync(home, { recursive: true });
  fs.mkdirSync(support, { recursive: true });
  const manifest = JSON.parse(fs.readFileSync(join(dir, "package.json"), "utf8"));
  const probe = makeProbe(createHarness, bootConfig, home);
  const results = [];
  const write = () => fs.writeFileSync(reportFile, JSON.stringify(results));

  for (const command of manifest.commands ?? []) {
    const file = join(dir, `${command.name}.js`);
    const mode = command.mode ?? "view";
    if (!fs.existsSync(file)) {
      results.push({ name: command.name, mode, check: "static", status: "fail", reason: "no built bundle" });
      write();
      continue;
    }
    const code = fs.readFileSync(file, "utf8");
    const gaps = staticGaps(code, dir, probe);
    const prefs = [...(manifest.preferences ?? []), ...(command.preferences ?? [])];
    const needsSetup = prefs.some((p) => p.required && p.default === undefined);
    const preferences = Object.fromEntries(
      prefs.map((p) => {
        const value = preferenceDefault(p);
        return [p.name, value === "" && p.required ? PLACEHOLDER : value];
      }),
    );
    let outcome;
    try {
      outcome = await execute({
        createHarness, bootConfig, code, file, dir, command, mode, preferences, settle, home, support, scratch,
      });
    } catch (error) {
      outcome = { check: mode === "no-view" ? "load" : "render", renders: 0, failures: [String(error?.message ?? error)] };
    }
    results.push(
      classify({ name: command.name, mode, gaps, ...outcome, needsSetup: needsSetup || !!outcome.signsIn }),
    );
    write();
  }
  write();
  process.exit(0);
}

/// One long-lived context answers "does this path exist in the shim?" for every command.
function makeProbe(createHarness, bootConfig, home) {
  const harness = createHarness();
  harness.boot(bootConfig({ node: { ...bootConfig().node, homedir: home, env: { HOME: home } } }));
  const code = `globalThis.__compat = (request, path) => {
    let module;
    try { module = require(request); } catch { return "unresolved"; }
    if (!path) {
      const marker = module?.["__valcastProbe" + "Member"];
      if (typeof marker !== "function") return "ok";
      const refuses = Function.prototype.toString.call(marker);
      const members = Object.keys(module).map((key) => module[key]);
      return members.every((m) => typeof m === "function" && Function.prototype.toString.call(m) === refuses)
        ? "stub" : "ok";
    }
    let value = module;
    for (const key of path.split(".")) {
      if (value == null || !(key in Object(value))) return "missing";
      value = value[key];
    }
    return typeof value === "function" ? "function" : "ok";
  };
  module.exports = { default: async () => {} };`;
  harness.start("probe", code, "/probe.js", "/", "no-view", {});
  return (request, path) => harness.call(`__compat(${JSON.stringify(request)}, ${JSON.stringify(path ?? "")})`);
}

const BUILTIN = /^(node:)?[a-z_]+(\/[a-z_]+)?$/;

function staticGaps(code, dir, probe) {
  const gaps = [];
  const requests = new Set([...code.matchAll(/\brequire\(\s*["']([^"']+)["']\s*\)/g)].map((m) => m[1]));
  for (const request of requests) {
    if (request.startsWith(".") || request.startsWith("/")) continue;
    const root = request.startsWith("@") ? request.split("/").slice(0, 2).join("/") : request.split("/")[0];
    if (fs.existsSync(join(dir, "node_modules", root))) continue;
    const verdict = probe(request);
    if (verdict === "unresolved") gaps.push({ kind: "module", key: `require("${request}")` });
    else if (verdict === "stub" && BUILTIN.test(request)) {
      gaps.push({ kind: "builtin", key: `node:${request.replace(/^node:/, "")} (refuse-on-use stub)` });
    }
  }
  // Only esbuild's own `import_*` names: a minified bundle reuses `e` or `t` across scopes.
  const bindings = [
    ...code.matchAll(/\b(import_[\w$]+)\s*=\s*(?:__toESM\()?require\(\s*["']@raycast\/api["']\s*\)/g),
  ].map((m) => m[1]);
  const paths = new Set();
  for (const binding of new Set(bindings)) {
    const escaped = binding.replace(/\$/g, "\\$");
    for (const m of code.matchAll(new RegExp(`\\b${escaped}\\.([A-Za-z_$][\\w$]*)(?:\\.([A-Za-z_$][\\w$]*))?`, "g"))) {
      paths.add(m[1]);
      if (m[2]) paths.add(`${m[1]}.${m[2]}`);
    }
  }
  for (const path of paths) {
    const top = path.split(".")[0];
    if (path === "default" || path === "__esModule") continue;
    const verdict = probe("@raycast/api", path);
    if (verdict === "missing") {
      // `Action.Style` missing reports once, not again for each `Action.Style.X` beneath it.
      if (path.includes(".") && probe("@raycast/api", top) === "missing") continue;
      gaps.push({ kind: COSMETIC_NAMESPACES.has(top) ? "cosmetic" : "api", key: path });
    } else if (UNAVAILABLE_SERVICES.has(top) && path.includes(".") && verdict === "function") {
      gaps.push({ kind: "unavailable", key: path });
    }
  }
  return gaps;
}

async function execute({ createHarness, bootConfig, code, file, dir, command, mode, preferences, settle, home, support, scratch }) {
  const rejections = [];
  const onRejection = (error) => rejections.push(String(error?.message ?? error));
  process.on("unhandledRejection", onRejection);
  process.on("uncaughtException", onRejection);
  const seen = new Set();
  const harness = createHarness({ stubs: hostStubs(seen) });
  fenceHost(harness.context.__tinycastHost, scratch);
  harness.boot(
    bootConfig({
      node: { ...bootConfig().node, homedir: home, cwd: home, env: { HOME: home, PATH: "/usr/bin:/bin" } },
      environment: {
        ...bootConfig().environment,
        extensionName: dir.split(sep).at(-1),
        commandName: command.name,
        commandMode: mode,
        assetsPath: join(dir, "assets"),
        supportPath: support,
      },
      preferences,
    }),
  );
  const loadOnly = mode === "no-view";
  // Evaluates every top-level require, then swaps in a no-op so the action never runs.
  const body = loadOnly ? `${code}\n;module.exports = { default: async () => {} };` : code;
  try {
    harness.start("s1", body, file, dir, loadOnly ? "no-view" : mode, {});
  } catch (error) {
    harness.state.failures.push(String(error?.message ?? error));
  }
  await new Promise((done) => setTimeout(done, loadOnly ? 200 : settle));
  const renders = harness.state.trees.length;
  const failures = [...harness.state.failures, ...rejections.filter((m) => !m.startsWith("harness:"))];
  try {
    harness.stop("s1");
  } catch {}
  process.off("unhandledRejection", onRejection);
  process.off("uncaughtException", onRejection);
  const signsIn = [...seen].some((name) => name.startsWith("oauth."));
  return { check: loadOnly ? "load" : "render", renders, failures, signsIn };
}

/// Real network, refused processes, and an empty answer for the app-only host calls (OAuth tokens,
/// storage, window, toasts) that test.mjs leaves unanswered: the app answers them without failing.
function hostStubs(seen) {
  const passthrough = /^(fetch|dns|websocket)\.|^(storage\.(get|all)|clipboard\.readText|feedback\.showToast|system\.(frontmostApplication|applications))$/;
  return new Proxy({}, {
    get(_, name) {
      if (typeof name !== "string" || passthrough.test(name)) return undefined;
      seen.add(name);
      if (name === "oauth.authorize") {
        return () => Promise.reject(new Error("harness: no browser sign-in when headless"));
      }
      if (name === "system.selectedText") {
        return () => Promise.reject(new Error("harness: nothing is selected"));
      }
      if (name === "system.selectedFinderItems") return () => [];
      if (name === "proc.wait") return () => ({ stdout: "", stderr: "", status: 1 });
      if (name.startsWith("proc.")) return () => null;
      if (name === "clipboard.read") return () => ({});
      return () => null;
    },
  });
}

/// The worker's last line of defence inside the process; sandbox-exec is the first.
function fenceHost(host, scratch) {
  const inScratch = (path) => {
    if (typeof path !== "string") return false;
    const resolved = resolve(path);
    return resolved === scratch || resolved.startsWith(scratch + sep);
  };
  const writes = new Set(["fs.writeFile", "fs.mkdir", "fs.utimes", "fs.mkdtemp", "fs.remove", "fs.chmod", "fs.write"]);
  const original = host.invokeSync.bind(host);
  host.invokeSync = (api, method, argsJson) => {
    const name = `${api}.${method}`;
    const args = JSON.parse(argsJson);
    const deny = (code) => JSON.stringify({ ok: false, error: `${code}: denied by the compat sandbox (${name})`, code });
    if (api === "proc") return deny("EPERM");
    if (name === "fs.open" && /[wa+]/.test(String(args[1] ?? "r")) && !inScratch(args[0])) return deny("EACCES");
    if ((name === "fs.rename" || name === "fs.copyFile") && !inScratch(args[1])) return deny("EACCES");
    if (writes.has(name) && name !== "fs.write" && !inScratch(args[0])) return deny("EACCES");
    return original(api, method, argsJson);
  };
}

function classify({ name, mode, gaps: found, needsSetup, check, renders, failures: raw }) {
  const failures = raw.filter((f) => !ENVIRONMENTAL.test(String(f)));
  const environmental = raw.find((f) => ENVIRONMENTAL.test(String(f)));
  const gapKeys = failures.map(failureGap).filter(Boolean);
  const loaded = check === "load" ? !gapKeys.some((g) => g.kind === "module") : renders > 0;
  // A bundle that loaded or drew never reached its require: it sits behind a try or an unused branch.
  const gaps = found.map((g) => (g.kind === "module" && loaded && !gapKeys.some((k) => k.key === g.key) ? { ...g, kind: "lazy-module" } : g));
  const real = gaps.filter((g) => STATUS_GAPS.has(g.kind));
  const blocking = gaps.find((g) => g.kind === "module");
  const firstFailure = failures[0] ? normalizeFailure(failures[0]) : undefined;
  const allGaps = [...gaps, ...gapKeys];
  let status;
  let reason;
  let note;
  if (check === "load") {
    status = failures.length || blocking ? "fail" : real.length ? "partial" : "pass";
    reason = firstFailure ?? blocking?.key ?? real.map((g) => g.key).slice(0, 3).join(", ");
  } else if (renders === 0) {
    status = "fail";
    reason = firstFailure ?? blocking?.key ?? "no first frame within the settle window";
  } else if (failures.length && !real.length && !gapKeys.length && needsSetup) {
    // Signed out or unconfigured: rendering and then reporting it is all Raycast would do too.
    status = "pass";
    note = `after the first frame: ${firstFailure}`;
  } else if (failures.length || real.length) {
    status = "partial";
    reason = firstFailure ?? real.map((g) => g.key).slice(0, 3).join(", ");
  } else {
    status = "pass";
  }
  if (environmental && status === "pass") note ??= `headless machine: ${normalizeFailure(environmental).slice(0, 120)}`;
  return { name, mode, check, status, reason: reason || note || undefined, needsSetup, renders, gaps: dedupe(allGaps) };
}

function dedupe(gaps) {
  const seen = new Map();
  for (const gap of gaps) if (!seen.has(gap.key)) seen.set(gap.key, gap);
  return [...seen.values()];
}

function normalizeFailure(message) {
  return String(message).split("\n")[0].replace(/\s+/g, " ").slice(0, 200);
}

/// Errors about the harness's empty home, missing tools or the sandbox, not about the runtime.
const ENVIRONMENTAL = /ENOENT|no such file|does not exist|EPERM|EACCES|denied by the compat sandbox|Command failed|harness:|not installed/i;

/// Failure text that names a runtime gap becomes one; network and credential errors do not.
function failureGap(message) {
  const text = String(message);
  let m = text.match(/Cannot find module '([^']+)'/);
  if (m) return { kind: "module", key: `require("${m[1]}")` };
  m = text.match(/([\w.]+) is not (?:supported|available)/);
  if (m) return { kind: "unavailable", key: m[1] };
  m = text.match(/^(?:TypeError: )?([\w$.]+(?:\(\.\.\.\))?(?:\.[\w$]+)*) is not a function/);
  if (m) return { kind: "runtime", key: `${m[1]} is not a function` };
  m = text.match(/^ReferenceError: ([\w$]+) is not defined/);
  if (m) return { kind: "runtime", key: `${m[1]} is not defined` };
  m = text.match(/Minified React error #(\d+)/);
  if (m) return { kind: "runtime", key: `React error #${m[1]}` };
  m = text.match(/^(?:TypeError: )?([\w$.]+) is not a constructor/);
  if (m) return { kind: "runtime", key: `${m[1]} is not a constructor` };
  return undefined;
}

// Last, so every module-level constant above is initialised before either half runs.
if (process.argv[2] === "--worker") {
  await runWorker(process.argv[3], process.argv[4], Number(process.argv[5]));
} else {
  await runSurvey();
}
