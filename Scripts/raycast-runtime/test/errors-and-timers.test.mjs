import test from "node:test";
import assert from "node:assert/strict";
import { bootConfig, createHarness } from "../test.mjs";

const wait = (ms = 10) => new Promise((resolve) => setTimeout(resolve, ms));

async function waitUntil(predicate, timeoutMs = 2000) {
  const deadline = Date.now() + timeoutMs;
  while (!predicate()) {
    if (Date.now() >= deadline) break;
    await wait(10);
  }
}

function findNode(tree, type) {
  const stack = [...(tree?.children ?? [])];
  while (stack.length) {
    const node = stack.shift();
    if (node.type === type) return node;
    stack.push(...(node.children ?? []));
    for (const value of Object.values(node.props ?? {})) {
      if (value && typeof value === "object" && value.type) stack.push(value);
      else if (Array.isArray(value)) stack.push(...value.filter((entry) => entry && entry.type));
    }
  }
  return undefined;
}

test("React error boundary catches child render throws and renders fallback cleanly", async () => {
  const code = `
    const React = require("react");
    const { Detail } = require("@raycast/api");
    const h = React.createElement;
    class Boundary extends React.Component {
      constructor(props) {
        super(props);
        this.state = { error: null };
      }
      static getDerivedStateFromError(error) {
        return { error: error.message };
      }
      render() {
        if (this.state.error) return h(Detail, { markdown: "Caught: " + this.state.error });
        return this.props.children;
      }
    }
    function Explode() {
      throw new Error("render-boom");
    }
    module.exports = function Command() {
      return h(Boundary, null, h(Explode));
    };
  `;
  const harness = createHarness();
  harness.boot(bootConfig());
  harness.start("s1", code, "/test/boundary.js", "/test", "view", {});
  await waitUntil(() => Boolean(findNode(harness.state.trees.at(-1), "Detail")));
  try {
    const detail = findNode(harness.state.trees.at(-1), "Detail");
    assert.equal(detail?.props.markdown, "Caught: render-boom");
  } finally {
    harness.stop("s1");
  }
});

test("invalid exports and async no-view rejections report descriptive failures", async () => {
  {
    const harness = createHarness();
    harness.boot(bootConfig());
    harness.start("s1", "module.exports = { notAFunction: true };", "/test/bad-view.js", "/test", "view", {});
    await waitUntil(() => harness.state.failures.length > 0);
    assert.ok(harness.state.failures.some((m) => m.includes("must default-export a React component")));
    harness.stop("s1");
  }

  {
    const harness = createHarness();
    harness.boot(bootConfig());
    harness.start(
      "s1",
      'module.exports = async function() { throw new Error("async-noview-boom"); };',
      "/test/bad-noview.js",
      "/test",
      "no-view",
      {},
    );
    await waitUntil(() => harness.state.failures.length > 0);
    assert.equal(harness.state.finished, false);
    assert.ok(harness.state.failures.some((m) => m.includes("async-noview-boom")));
    harness.stop("s1");
  }
});

test("timers support setTimeout, setInterval, clearInterval, Timeout.close(), and isolate throwing callbacks", async () => {
  const code = `
    const React = require("react");
    const { Detail } = require("@raycast/api");
    const h = React.createElement;
    module.exports = function Command() {
      const [ticks, setTicks] = React.useState(0);
      React.useEffect(() => {
        const handle = setInterval(() => {
          setTicks((n) => {
            const next = n + 1;
            if (next >= 2) handle.close();
            return next;
          });
        }, 15);
        const cancelled = setTimeout(() => {
          globalThis.__shouldNotRun = true;
        }, 15);
        clearTimeout(cancelled);
        setTimeout(() => {
          throw new Error("timer-boom");
        }, 20);
        return () => clearInterval(handle);
      }, []);
      return h(Detail, { markdown: "Ticks: " + ticks });
    };
  `;
  const harness = createHarness();
  harness.boot(bootConfig());
  harness.start("s1", code, "/test/timers.js", "/test", "view", {});
  await waitUntil(
    () =>
      findNode(harness.state.trees.at(-1), "Detail")?.props.markdown === "Ticks: 2" &&
      harness.state.failures.some((m) => m.includes("timer-boom")),
  );
  try {
    assert.equal(harness.call("globalThis.__shouldNotRun"), undefined);
    assert.equal(findNode(harness.state.trees.at(-1), "Detail")?.props.markdown, "Ticks: 2");
    assert.ok(harness.state.failures.some((m) => m.includes("timer-boom")));
  } finally {
    harness.stop("s1");
  }
});

test("host call rejections reject caller promises cleanly instead of hanging", async () => {
  const harness = createHarness({
    stubs: {
      "clipboard.readText": () => {
        throw new Error("clipboard denied");
      },
    },
  });
  harness.boot(bootConfig());
  const code = `
    const { Clipboard } = require("@raycast/api");
    module.exports = async function Command() {
      try {
        await Clipboard.readText();
        globalThis.__caught = "none";
      } catch (error) {
        globalThis.__caught = error.message;
      }
    };
  `;
  harness.start("s1", code, "/test/reject.js", "/test", "no-view", {});
  await waitUntil(() => harness.state.finished);
  try {
    assert.deepEqual(harness.state.failures, []);
    assert.equal(harness.state.finished, true);
    assert.equal(harness.call("globalThis.__caught"), "clipboard denied");
  } finally {
    harness.stop("s1");
  }
});
