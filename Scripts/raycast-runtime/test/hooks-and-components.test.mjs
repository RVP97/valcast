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

function findAllNodes(tree, type) {
  const found = [];
  const stack = [...(tree?.children ?? [])];
  while (stack.length) {
    const node = stack.shift();
    if (node.type === type) found.push(node);
    stack.push(...(node.children ?? []));
    for (const value of Object.values(node.props ?? {})) {
      if (value && typeof value === "object" && value.type) stack.push(value);
      else if (Array.isArray(value)) stack.push(...value.filter((entry) => entry && entry.type));
    }
  }
  return found;
}

test("NavigationRoot pushes and pops screens while keeping root state mounted", async () => {
  const code = `
    const React = require("react");
    const { List, Detail, ActionPanel, Action, useNavigation } = require("@raycast/api");
    const h = React.createElement;
    function Sub({ value }) {
      return h(Detail, { markdown: "Sub: " + value });
    }
    module.exports = function Command() {
      const [count, setCount] = React.useState(0);
      const { push } = useNavigation();
      return h(
        List,
        null,
        h(List.Item, {
          title: "Count " + count,
          actions: h(
            ActionPanel,
            null,
            h(Action, { title: "Inc", onAction: () => setCount((c) => c + 1) }),
            h(Action, { title: "Push", onAction: () => push(h(Sub, { value: count })) }),
          ),
        }),
      );
    };
  `;
  const harness = createHarness();
  harness.boot(bootConfig());
  harness.start("s1", code, "/test/nav.js", "/test", "view", {});
  await waitUntil(() => findAllNodes(harness.state.trees.at(-1), "Action").length === 2);
  try {
    const actions = findAllNodes(harness.state.trees.at(-1), "Action");
    harness.dispatch("s1", actions[0].props.onAction.$fn);
    await waitUntil(() => findNode(harness.state.trees.at(-1), "List.Item")?.props.title === "Count 1");
    assert.equal(findNode(harness.state.trees.at(-1), "List.Item").props.title, "Count 1");

    const updatedActions = findAllNodes(harness.state.trees.at(-1), "Action");
    harness.dispatch("s1", updatedActions[1].props.onAction.$fn);
    await waitUntil(() => harness.state.navigationDepth === 2 && findAllNodes(harness.state.trees.at(-1), "__screen").length === 2);
    assert.equal(harness.state.navigationDepth, 2);
    const screens = findAllNodes(harness.state.trees.at(-1), "__screen");
    assert.equal(screens.length, 2);
    assert.equal(screens[0].props.active, false);
    assert.equal(screens[1].props.active, true);
    assert.equal(findNode(screens[1], "Detail").props.markdown, "Sub: 1");

    assert.equal(harness.call(`__valcast.popNavigation("s1")`), "1");
    await waitUntil(() => harness.state.navigationDepth === 1);
    assert.equal(harness.state.navigationDepth, 1);
    assert.equal(findNode(harness.state.trees.at(-1), "List.Item").props.title, "Count 1");
    assert.equal(harness.call(`__valcast.popNavigation("s1")`), "0");
  } finally {
    harness.stop("s1");
  }
});

test("Form restores storeValue fields, supports ref.reset/focus, and unregisters unmounted fields on submit", async () => {
  const storedCalls = [];
  const fieldCommands = [];
  const harness = createHarness({
    stubs: {
      "form.store": (args) => {
        storedCalls.push(args);
        return null;
      },
    },
  });
  harness.context.__valcastHost.fieldCommand = (cmd, fieldId) => fieldCommands.push([cmd, fieldId]);
  harness.boot(
    bootConfig({
      environment: { ...bootConfig().environment, commandName: "profile" },
      formValues: { savedName: JSON.stringify("Persisted Ada") },
    }),
  );

  const code = `
    const React = require("react");
    const { Form, ActionPanel, Action } = require("@raycast/api");
    const h = React.createElement;
    module.exports = function Command() {
      const [showExtra, setShowExtra] = React.useState(true);
      const nameRef = React.useRef(null);
      return h(
        Form,
        {
          actions: h(
            ActionPanel,
            null,
            h(Action.SubmitForm, {
              title: "Submit",
              onSubmit: (values) => { globalThis.__submitted = values; },
            }),
            h(Action, { title: "Toggle Extra", onAction: () => setShowExtra((v) => !v) }),
            h(Action, { title: "Reset & Focus", onAction: () => { nameRef.current.reset(); nameRef.current.focus(); } }),
          ),
        },
        h(Form.TextField, { id: "savedName", ref: nameRef, defaultValue: "Default Ada", storeValue: true }),
        showExtra ? h(Form.TextField, { id: "extra", defaultValue: "temporary", storeValue: true }) : null,
      );
    };
  `;
  harness.start("s1", code, "/test/form.js", "/test", "view", {});
  await waitUntil(() => findAllNodes(harness.state.trees.at(-1), "Form.TextField").length === 2);
  try {
    // Initially restored from boot.formValues.
    const fields = findAllNodes(harness.state.trees.at(-1), "Form.TextField");
    assert.equal(fields.length, 2);
    assert.equal(fields[0].props.value, "Persisted Ada");
    assert.equal(fields[1].props.value, "temporary");

    // Reset & Focus calls setValue(defaultValue) and host.fieldCommand("focus", "savedName").
    let actions = findAllNodes(harness.state.trees.at(-1), "Action");
    harness.dispatch("s1", actions[2].props.onAction.$fn);
    await waitUntil(() => findAllNodes(harness.state.trees.at(-1), "Form.TextField")[0]?.props.value === "Default Ada");
    assert.deepEqual(fieldCommands, [["focus", "savedName"]]);
    assert.equal(findAllNodes(harness.state.trees.at(-1), "Form.TextField")[0].props.value, "Default Ada");

    // Unmount the conditional field `extra`, then submit.
    actions = findAllNodes(harness.state.trees.at(-1), "Action");
    harness.dispatch("s1", actions[1].props.onAction.$fn);
    await waitUntil(() => findAllNodes(harness.state.trees.at(-1), "Form.TextField").length === 1);
    assert.equal(findAllNodes(harness.state.trees.at(-1), "Form.TextField").length, 1);

    actions = findAllNodes(harness.state.trees.at(-1), "Action");
    harness.dispatch("s1", actions[0].props.onAction.$fn);
    await waitUntil(() => Boolean(harness.call("globalThis.__submitted")) && storedCalls.length === 1);

    const submitted = JSON.parse(JSON.stringify(harness.call("globalThis.__submitted")));
    assert.deepEqual(submitted, { savedName: "Default Ada" });
    assert.equal("extra" in submitted, false);
    assert.equal(storedCalls.length, 1);
    assert.deepEqual(storedCalls[0], ["profile", { savedName: JSON.stringify("Default Ada") }]);
  } finally {
    harness.stop("s1");
  }
});

test("List sets filtering defaults and throttles onSearchTextChange cleanly", async () => {
  const code = `
    const React = require("react");
    const { List } = require("@raycast/api");
    const h = React.createElement;
    globalThis.__queries = [];
    module.exports = function Command() {
      return h(List, {
        throttle: true,
        onSearchTextChange: (text) => globalThis.__queries.push(text),
      });
    };
  `;
  const harness = createHarness();
  harness.boot(bootConfig());
  harness.start("s1", code, "/test/list.js", "/test", "view", {});
  await waitUntil(() => Boolean(findNode(harness.state.trees.at(-1), "List")));
  try {
    const list = findNode(harness.state.trees.at(-1), "List");
    assert.equal(list.props.filtering, false);
    harness.dispatch("s1", list.props.onSearchTextChange.$fn, ["v"]);
    harness.dispatch("s1", list.props.onSearchTextChange.$fn, ["va"]);
    harness.dispatch("s1", list.props.onSearchTextChange.$fn, ["val"]);
    assert.deepEqual(Array.from(harness.call("globalThis.__queries")), []);
    await waitUntil(() => harness.call("globalThis.__queries.length") === 1, 2000);
    assert.deepEqual(Array.from(harness.call("globalThis.__queries")), ["val"]);
  } finally {
    harness.stop("s1");
  }
});

test("async default-exported components resolve and render without infinite suspend", async () => {
  const code = `
    const React = require("react");
    const { Detail } = require("@raycast/api");
    const h = React.createElement;
    module.exports = async function Command() {
      await Promise.resolve();
      return h(Detail, { markdown: "Loaded async" });
    };
  `;
  const harness = createHarness();
  harness.boot(bootConfig());
  harness.start("s1", code, "/test/async.js", "/test", "view", {});
  await waitUntil(() => findNode(harness.state.trees.at(-1), "Detail")?.props.markdown === "Loaded async");
  try {
    assert.deepEqual(harness.state.failures, []);
    const detail = findNode(harness.state.trees.at(-1), "Detail");
    assert.equal(detail?.props.markdown, "Loaded async");
  } finally {
    harness.stop("s1");
  }
});
