import test from "node:test";
import assert from "node:assert/strict";
import { bootConfig, createHarness } from "../test.mjs";

const wait = (ms = 40) => new Promise((resolve) => setTimeout(resolve, ms));

async function waitUntil(predicate, timeoutMs = 1500) {
  const deadline = Date.now() + timeoutMs;
  while (!predicate()) {
    if (Date.now() >= deadline) break;
    await wait(10);
  }
}

test("Cache synchronizes state and subscribers across instances sharing a namespace", async () => {
  const persisted = [];
  const cleared = [];
  const harness = createHarness({
    stubs: {
      "cache.set": (args) => {
        persisted.push(args);
        return null;
      },
      "cache.clear": (args) => {
        cleared.push(args);
        return null;
      },
    },
  });
  harness.boot(
    bootConfig({
      caches: {
        shared: { seed: "initial" },
        other: { seed: "isolated" },
      },
    }),
  );

  const code = `
    const { Cache } = require("@raycast/api");
    module.exports = async function Command() {
      const a = new Cache({ namespace: "shared" });
      const b = new Cache({ namespace: "shared" });
      const other = new Cache({ namespace: "other" });
      const events = [];
      const unsubscribe = b.subscribe((k, v) => events.push([k, v]));

      // Unbound methods (as used by useSyncExternalStore) must work.
      const { get, set, has, remove } = a;
      const before = get("seed");
      set("token", "abc123");
      const fromB = b.get("token");
      const fromFresh = new Cache({ namespace: "shared" }).get("token");
      const isolated = other.has("token");
      const removed = remove("token");
      b.clear({ notifySubscribers: false });
      const emptyAfterClear = a.isEmpty;
      unsubscribe();
      a.set("after-unsub", "1");

      globalThis.__cacheReport = {
        before,
        fromB,
        fromFresh,
        isolated,
        removed,
        emptyAfterClear,
        events,
      };
    };
  `;
  harness.start("s1", code, "/test/cache.js", "/test", "no-view", {});
  await waitUntil(() => harness.state.finished);
  try {
    assert.deepEqual(harness.state.failures, []);
    const report = harness.call("globalThis.__cacheReport");
    assert.equal(report.before, "initial");
    assert.equal(report.fromB, "abc123");
    assert.equal(report.fromFresh, "abc123");
    assert.equal(report.isolated, false);
    assert.equal(report.removed, true);
    assert.equal(report.emptyAfterClear, true);
    assert.deepEqual(
      Array.from(report.events, (pair) => Array.from(pair)),
      [
        ["token", "abc123"],
        ["token", undefined],
      ],
    );
    assert.deepEqual(cleared, [["shared"]]);
    assert.ok(persisted.some(([ns, k, v]) => ns === "shared" && k === "token" && v === "abc123"));
  } finally {
    harness.stop("s1");
  }
});

test("environment Proxy accurately reports own keys and preferences returns an isolated copy", async () => {
  const harness = createHarness();
  harness.boot(
    bootConfig({
      environment: {
        ...bootConfig().environment,
        extensionName: "banxico",
        appearance: "dark",
      },
      preferences: { series: "SF43718" },
    }),
  );

  const code = `
    const { environment, getPreferenceValues } = require("@raycast/api");
    module.exports = async function Command() {
      const prefs = getPreferenceValues();
      prefs.series = "mutated";
      const prefsAgain = getPreferenceValues();
      globalThis.__envReport = {
        extensionName: environment.extensionName,
        canAccessAI: environment.canAccess("AI"),
        hasExisting: Object.hasOwn(environment, "appearance"),
        hasMissing: Object.hasOwn(environment, "doesNotExist"),
        inExisting: "appearance" in environment,
        inMissing: "doesNotExist" in environment,
        spreadKeys: Object.keys({ ...environment }),
        prefsSeries: prefsAgain.series,
      };
    };
  `;
  harness.start("s1", code, "/test/env.js", "/test", "no-view", {});
  await waitUntil(() => harness.state.finished);
  try {
    assert.deepEqual(harness.state.failures, []);
    const report = harness.call("globalThis.__envReport");
    assert.equal(report.extensionName, "banxico");
    assert.equal(report.canAccessAI, false);
    assert.equal(report.hasExisting, true);
    assert.equal(report.hasMissing, false);
    assert.equal(report.inExisting, true);
    assert.equal(report.inMissing, false);
    assert.ok(report.spreadKeys.includes("appearance"));
    assert.equal(report.prefsSeries, "SF43718");
  } finally {
    harness.stop("s1");
  }
});

test("runToastAction passes the live Toast instance, cleans up tokens on hide, and reports callback errors", async () => {
  const toastCalls = [];
  let capturedToken = null;
  let errorToken = null;
  const harness = createHarness({
    stubs: {
      "feedback.showToast": ([payload]) => {
        toastCalls.push(["show", payload]);
        if (payload.title === "Working") capturedToken = payload.primaryAction.token;
        if (payload.title === "Boom") errorToken = payload.primaryAction.token;
        return `toast-${toastCalls.length}`;
      },
      "feedback.updateToast": ([id, payload]) => {
        toastCalls.push(["update", id, payload]);
        return null;
      },
      "feedback.hideToast": ([id]) => {
        toastCalls.push(["hide", id]);
        return null;
      },
    },
  });
  harness.boot(bootConfig());

  const code = `
    const React = require("react");
    const { Detail, showToast, Toast } = require("@raycast/api");
    const h = React.createElement;
    module.exports = function Command() {
      React.useEffect(() => {
        showToast({
          style: Toast.Style.Animated,
          title: "Working",
          primaryAction: {
            title: "Cancel",
            onAction: async (toast) => {
              toast.title = "Cancelled";
              await toast.hide();
              globalThis.__actionCount = (globalThis.__actionCount || 0) + 1;
            },
          },
        });
        showToast({
          style: Toast.Style.Failure,
          title: "Boom",
          primaryAction: {
            title: "Explode",
            onAction: async () => {
              throw new Error("toast-action-rejected");
            },
          },
        });
      }, []);
      return h(Detail, { markdown: "ready" });
    };
  `;
  harness.start("s1", code, "/test/toast.js", "/test", "view", {});
  await waitUntil(() => Boolean(capturedToken && errorToken));
  try {
    assert.ok(capturedToken);
    harness.call(`__valcast.runToastAction(${JSON.stringify(capturedToken)})`);
    await waitUntil(() => harness.call("globalThis.__actionCount") === 1);

    assert.equal(harness.call("globalThis.__actionCount"), 1);
    assert.ok(toastCalls.some(([kind, , payload]) => kind === "update" && payload.title === "Cancelled"));
    assert.ok(toastCalls.some(([kind]) => kind === "hide"));

    // After hide(), the token is cleaned up so firing it again is a no-op.
    harness.call(`__valcast.runToastAction(${JSON.stringify(capturedToken)})`);
    await wait();
    assert.equal(harness.call("globalThis.__actionCount"), 1);

    // Async rejection inside a toast action reports through uncaught handler -> session failure.
    assert.ok(errorToken);
    harness.call(`__valcast.runToastAction(${JSON.stringify(errorToken)})`);
    await waitUntil(() => harness.state.failures.some((msg) => msg.includes("toast-action-rejected")));
    assert.ok(harness.state.failures.some((msg) => msg.includes("toast-action-rejected")));
  } finally {
    harness.stop("s1");
  }
});

test("process.once fires at most once, AbortSignal.any cleans up listeners, and root '/' require does not hang", async () => {
  const harness = createHarness();
  harness.boot(bootConfig());

  const code = `
    const process = require("node:process");
    module.exports = async function Command() {
      let onceCount = 0;
      const fn = () => { onceCount++; };
      process.once("valcast-test-event", fn);
      process.emit("valcast-test-event");
      process.emit("valcast-test-event");

      let removedCount = 0;
      const removable = () => { removedCount++; };
      process.once("valcast-remove-event", removable);
      process.off("valcast-remove-event", removable);
      process.emit("valcast-remove-event");

      const c1 = new AbortController();
      const c2 = new AbortController();
      const already = AbortSignal.any([c1.signal, AbortSignal.abort("already")]);
      const activeListenersAfterPreAborted = c1.signal._listeners.size;

      const merged = AbortSignal.any([c1.signal, c2.signal]);
      c1.abort("first");
      const remainingOnC2 = c2.signal._listeners.size;

      let missingError = null;
      try {
        require("definitely-missing-pkg");
      } catch (error) {
        missingError = error.message;
      }

      globalThis.__shimReport = {
        onceCount,
        removedCount,
        alreadyAborted: already.aborted,
        alreadyReason: already.reason,
        activeListenersAfterPreAborted,
        mergedReason: merged.reason,
        remainingOnC2,
        missingError,
      };
    };
  `;
  // Intentionally pass dirname="/" to exercise resolvePackage root boundary.
  harness.start("s1", code, "/cmd.js", "/", "no-view", {});
  await wait();
  try {
    assert.deepEqual(harness.state.failures, []);
    const report = harness.call("globalThis.__shimReport");
    assert.equal(report.onceCount, 1);
    assert.equal(report.removedCount, 0);
    assert.equal(report.alreadyAborted, true);
    assert.equal(report.alreadyReason, "already");
    assert.equal(report.activeListenersAfterPreAborted, 0);
    assert.equal(report.mergedReason, "first");
    assert.equal(report.remainingOnC2, 0);
    assert.match(report.missingError, /Cannot find module 'definitely-missing-pkg'/);
  } finally {
    harness.stop("s1");
  }
});

test("unsupported namespaces reject with descriptive errors and confirmAlert invokes the chosen callback", async () => {
  let confirmResult = true;
  const harness = createHarness({
    stubs: {
      "feedback.confirmAlert": () => confirmResult,
    },
  });
  harness.boot(bootConfig());

  const code = `
    const { AI, BrowserExtension, WindowManagement, confirmAlert } = require("@raycast/api");
    module.exports = async function Command() {
      const errors = [];
      for (const call of [
        () => AI.ask("hi"),
        () => BrowserExtension.getTabs(),
        () => WindowManagement.getActiveWindow(),
      ]) {
        try {
          await call();
        } catch (error) {
          errors.push(error.message);
        }
      }
      const events = [];
      const first = await confirmAlert({
        title: "Proceed?",
        primaryAction: { title: "Yes", onAction: () => events.push("primary") },
        dismissAction: { title: "No", onAction: () => events.push("dismiss") },
      });
      globalThis.__sysReport = { errors, first, events };
    };
  `;
  harness.start("s1", code, "/test/sys.js", "/test", "no-view", {});
  await waitUntil(() => harness.state.finished);
  try {
    assert.deepEqual(harness.state.failures, []);
    const report = harness.call("globalThis.__sysReport");
    assert.equal(report.errors.length, 3);
    assert.match(report.errors[0], /AI\.ask is not supported/);
    assert.match(report.errors[1], /BrowserExtension\.getTabs is not supported/);
    assert.match(report.errors[2], /WindowManagement\.getActiveWindow is not supported/);
    assert.equal(report.first, true);
    assert.deepEqual(Array.from(report.events), ["primary"]);
  } finally {
    harness.stop("s1");
  }
});
