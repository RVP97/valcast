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

function startCommand(code, { mode = "view", config = {}, context = {}, stubs = {} } = {}) {
  const harness = createHarness({ stubs });
  harness.boot(bootConfig(config));
  harness.start("s1", code, "/test/cmd.js", "/test", mode, context);
  return harness;
}

test("reconciler folds __slot props, merges same-typed fragments, and drops raw React elements", async () => {
  const code = `
    const React = require("react");
    const { List, ActionPanel, Action } = require("@raycast/api");
    const h = React.createElement;
    module.exports = function Command() {
      return h(
        List,
        {
          strayElement: h("span", null, "ignored"),
          actions: h(ActionPanel, null, h(Action, { title: "Root Action", onAction: () => {} })),
        },
        h(List.Item, {
          id: "row-1",
          title: "Item",
          detail: h(
            React.Fragment,
            null,
            h(List.Item.Detail, { markdown: "# Title" }),
            h(List.Item.Detail, {
              metadata: h(
                List.Item.Detail.Metadata,
                null,
                h(List.Item.Detail.Metadata.Label, { title: "K", text: "V" }),
              ),
            }),
          ),
        }),
      );
    };
  `;
  const harness = startCommand(code);
  await waitUntil(() => harness.state.trees.length > 0);
  try {
    assert.deepEqual(harness.state.failures, []);
    const tree = harness.state.trees.at(-1);
    const list = findNode(tree, "List");
    assert.ok(list);
    assert.equal(list.props.strayElement, undefined);
    assert.equal(list.props.actions.type, "ActionPanel");

    const item = findNode(tree, "List.Item");
    assert.equal(item.props.detail.type, "List.Item.Detail");
    assert.equal(item.props.detail.props.markdown, "# Title");
    assert.equal(item.props.detail.props.metadata.type, "Detail.Metadata");
  } finally {
    harness.stop("s1");
  }
});

test("reconciler encodes Invalid Date as null and guards circular prop references without breaking shared DAG objects", async () => {
  const code = `
    const React = require("react");
    const { List } = require("@raycast/api");
    const h = React.createElement;
    module.exports = function Command() {
      const sharedIcon = { source: "star.svg", tintColor: "#ffcc00" };
      const cyclic = { label: "ok" };
      cyclic.self = cyclic;
      return h(
        List,
        null,
        h(List.Item, {
          id: "safe",
          title: "Safe",
          icon: sharedIcon,
          accessories: [
            { date: new Date("invalid") },
            { date: new Date("2026-06-01T12:00:00.000Z") },
            { icon: sharedIcon },
            { meta: cyclic },
          ],
        }),
      );
    };
  `;
  const harness = startCommand(code);
  await waitUntil(() => harness.state.trees.length > 0);
  try {
    assert.deepEqual(harness.state.failures, []);
    const item = findNode(harness.state.trees.at(-1), "List.Item");
    assert.ok(item);
    assert.deepEqual(item.props.icon, { source: "star.svg", tintColor: "#ffcc00" });
    assert.equal(item.props.accessories[0].date, null);
    assert.deepEqual(item.props.accessories[1].date, { $date: "2026-06-01T12:00:00.000Z" });
    assert.deepEqual(item.props.accessories[2].icon, { source: "star.svg", tintColor: "#ffcc00" });
    assert.deepEqual(item.props.accessories[3].meta, { label: "ok" });
  } finally {
    harness.stop("s1");
  }
});

test("dispatch refreshes handler table across commits, revives $date args, and honors completesSession", async () => {
  const code = `
    const React = require("react");
    const { List, ActionPanel, Action } = require("@raycast/api");
    const h = React.createElement;
    module.exports = function Command() {
      const [step, setStep] = React.useState(0);
      return h(
        List,
        null,
        h(List.Item, {
          id: "step-" + step,
          title: "Step " + step,
          actions: h(
            ActionPanel,
            null,
            h(Action, {
              title: "Advance",
              onAction: async (payload) => {
                globalThis.__receivedDate = payload instanceof Date ? payload.toISOString() : null;
                setStep((n) => n + 1);
              },
            }),
          ),
        }),
      );
    };
  `;
  const harness = startCommand(code);
  await waitUntil(() => Boolean(findNode(harness.state.trees.at(-1), "Action")));
  try {
    const firstAction = findNode(harness.state.trees.at(-1), "Action");
    const firstHandler = firstAction.props.onAction.$fn;
    const dispatched = harness.call(
      `__valcast.dispatch("s1", ${JSON.stringify(firstHandler)}, '[{"$date":"2026-12-25T10:00:00.000Z"}]', true)`,
    );
    assert.equal(dispatched, "1");
    await waitUntil(() => findNode(harness.state.trees.at(-1), "List.Item")?.props.title === "Step 1");
    assert.equal(harness.call("globalThis.__receivedDate"), "2026-12-25T10:00:00.000Z");
    assert.equal(harness.state.finished, true);
    assert.equal(findNode(harness.state.trees.at(-1), "List.Item").props.title, "Step 1");

    // Missing handler ID returns "0" and still completes session when completesSession=true.
    harness.state.finished = false;
    const missing = harness.call(`__valcast.dispatch("s1", "999999:onAction", "[]", true)`);
    assert.equal(missing, "0");
    assert.equal(harness.state.finished, true);
  } finally {
    harness.stop("s1");
  }
});
