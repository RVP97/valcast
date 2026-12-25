// Shared Valcast Native Extension Wire Protocol v1 helpers and manifest validator.
// Implements the framing, message envelopes, RenderNode constructors, capability-enforced
// host bridge, and manifest validation defined in docs/native-extensions-rfc.md.

export const API_VERSION = 1;
export const MAX_FRAME_BYTES = 4 * 1024 * 1024; // 4 MiB per RFC §4.3
export const SCHEMA_URL = "https://valcast.vallepinto.com/schemas/extension-v1.json";

const REVERSE_DNS_RE = /^[a-z][a-z0-9-]*(\.[a-z0-9-]+){2,}$/;
const SEMVER_RE = /^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/;
const RUNTIME_KINDS = new Set(["swift-process", "js-worker"]);
const COMMAND_MODES = new Set(["view", "no-view", "menu-bar", "shelf-action", "notch-status"]);
const CLIPBOARD_SCOPES = new Set(["none", "write-only", "read-write"]);
const FILESYSTEM_SCOPES = new Set(["none", "picker", "scoped-read"]);
const PREF_TYPES = new Set(["textfield", "secret", "checkbox", "dropdown"]);
const HTTP_METHODS = new Set(["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD"]);

// ─── Length-Prefixed Framing (PipeFraming-compatible) ───────────────

export function encodeFrame(message) {
  const payload = Buffer.from(JSON.stringify(message), "utf8");
  if (payload.byteLength > MAX_FRAME_BYTES) {
    throw new RangeError(`Frame exceeds ${MAX_FRAME_BYTES} byte limit (${payload.byteLength} bytes).`);
  }
  const header = Buffer.alloc(4);
  header.writeUInt32BE(payload.byteLength, 0);
  return Buffer.concat([header, payload]);
}

export function decodeFrames(buffer) {
  const buf = Buffer.isBuffer(buffer) ? buffer : Buffer.from(buffer);
  const messages = [];
  let offset = 0;
  while (offset + 4 <= buf.length) {
    const length = buf.readUInt32BE(offset);
    if (length > MAX_FRAME_BYTES) {
      throw new RangeError(`Incoming frame exceeds ${MAX_FRAME_BYTES} byte limit (${length} bytes).`);
    }
    if (offset + 4 + length > buf.length) break;
    const raw = buf.subarray(offset + 4, offset + 4 + length).toString("utf8");
    messages.push(JSON.parse(raw));
    offset += 4 + length;
  }
  return { messages, remainder: buf.subarray(offset) };
}

// ─── Extension -> Host Wire Envelopes (RFC §5.2) ────────────────────

export function readyEnvelope(extensionVersion) {
  return { type: "ready", apiVersion: API_VERSION, extensionVersion };
}

export function renderEnvelope(sessionId, revision, root) {
  return { type: "render", sessionId, revision, root };
}

export function completeEnvelope(sessionId, { hud, closePalette = true } = {}) {
  return {
    type: "complete",
    sessionId,
    ...(hud !== undefined ? { hud } : {}),
    closePalette,
  };
}

export function errorEnvelope(sessionId, message, recoverable = true) {
  return { type: "error", sessionId, message: String(message), recoverable: Boolean(recoverable) };
}

// ─── Declarative RenderNode Builders (RFC §5.3) ─────────────────────

export function node(type, props = {}, children = []) {
  return {
    type,
    props,
    children: children.filter((child) => child !== null && child !== undefined),
  };
}

export function actionCopy(title, content, shortcut) {
  return node("Action.CopyToClipboard", {
    title,
    content: String(content),
    ...(shortcut ? { shortcut } : {}),
  });
}

export function actionOpenInBrowser(title, url, shortcut) {
  return node("Action.OpenInBrowser", {
    title,
    url,
    ...(shortcut ? { shortcut } : {}),
  });
}

export function actionQuickLook(title, path) {
  return node("Action.QuickLook", { title, path });
}

export function actionSendToShelf(title, paths) {
  return node("Action.SendToShelf", { title, paths });
}

// ─── Capability-Enforced Host Bridge (RFC §6.1) ─────────────────────

export function assertNetworkAllowed(capabilities, urlString, method = "GET") {
  const network = capabilities?.network;
  if (!network || !Array.isArray(network.hosts) || network.hosts.length === 0) {
    throw new Error("Network capability is denied by manifest.");
  }
  const parsed = new URL(urlString);
  if (parsed.protocol !== "https:") {
    throw new Error(`Disallowed protocol "${parsed.protocol}" — only https: is permitted.`);
  }
  const hostname = parsed.hostname.toLowerCase();
  if (
    !network.allowLocalNetwork &&
    (hostname === "localhost" ||
      hostname.endsWith(".local") ||
      /^127\.|^10\.|^192\.168\.|^169\.254\.|^172\.(1[6-9]|2\d|3[01])\./.test(hostname))
  ) {
    throw new Error(`Local network host "${hostname}" is blocked by manifest policy.`);
  }
  const allowedHosts = network.hosts.map((h) => h.toLowerCase());
  if (!allowedHosts.includes(hostname)) {
    throw new Error(`Host "${hostname}" is not in manifest network allowlist.`);
  }
  const upperMethod = String(method).toUpperCase();
  const allowedMethods = (network.methods ?? ["GET"]).map((m) => m.toUpperCase());
  if (!allowedMethods.includes(upperMethod)) {
    throw new Error(`HTTP method "${upperMethod}" is not permitted by manifest.`);
  }
}

export function assertKeychainAllowed(capabilities, key) {
  const keys = capabilities?.keychain?.keys;
  if (!Array.isArray(keys) || !keys.includes(key)) {
    throw new Error(`Keychain key "${key}" is not declared in manifest capabilities.`);
  }
}

export function createCapabilityCheckedHost(manifest, rawHost) {
  const caps = manifest.capabilities ?? {};
  return {
    async httpFetch(url, options = {}) {
      const method = options.method ?? "GET";
      assertNetworkAllowed(caps, url, method);
      return rawHost.httpFetch(url, { ...options, method });
    },
    async keychainGet(key) {
      assertKeychainAllowed(caps, key);
      return rawHost.keychainGet(key);
    },
    async clipboardCopy(text) {
      if (caps.clipboard !== "write-only" && caps.clipboard !== "read-write") {
        throw new Error("Clipboard write capability is denied by manifest.");
      }
      return rawHost.clipboardCopy(String(text));
    },
  };
}

// ─── Manifest v1 Validator (RFC §3.1) ───────────────────────────────

export function validateManifest(manifest) {
  const errors = [];
  if (!manifest || typeof manifest !== "object" || Array.isArray(manifest)) {
    return { valid: false, errors: ["Manifest must be a JSON object."] };
  }
  if (manifest.$schema !== SCHEMA_URL) {
    errors.push(`$schema must equal "${SCHEMA_URL}".`);
  }
  if (manifest.apiVersion !== API_VERSION) {
    errors.push(`apiVersion must be ${API_VERSION}.`);
  }
  if (typeof manifest.id !== "string" || !REVERSE_DNS_RE.test(manifest.id)) {
    errors.push("id must be a reverse-DNS identifier (e.g. com.vallepinto.banxico).");
  }
  if (typeof manifest.name !== "string" || manifest.name.trim().length < 2) {
    errors.push("name must be a non-empty string.");
  }
  if (typeof manifest.version !== "string" || !SEMVER_RE.test(manifest.version)) {
    errors.push("version must be valid semver.");
  }
  if (typeof manifest.minValcastVersion !== "string" || !SEMVER_RE.test(manifest.minValcastVersion)) {
    errors.push("minValcastVersion must be valid semver.");
  }
  if (!manifest.author || typeof manifest.author.name !== "string" || !manifest.author.name.trim()) {
    errors.push("author.name is required.");
  }
  if (!manifest.runtime || !RUNTIME_KINDS.has(manifest.runtime.kind)) {
    errors.push("runtime.kind must be 'swift-process' or 'js-worker'.");
  }
  if (typeof manifest.runtime?.entrypoint !== "string" || !manifest.runtime.entrypoint.trim()) {
    errors.push("runtime.entrypoint is required.");
  }
  if (
    typeof manifest.runtime?.idleTimeoutSeconds !== "number" ||
    manifest.runtime.idleTimeoutSeconds < 0 ||
    manifest.runtime.idleTimeoutSeconds > 30
  ) {
    errors.push("runtime.idleTimeoutSeconds must be a number between 0 and 30.");
  }

  // Capabilities (explicit least-privilege required by RFC §3.2)
  const caps = manifest.capabilities;
  if (!caps || typeof caps !== "object") {
    errors.push("capabilities object is required.");
  } else {
    if (caps.network !== undefined) {
      if (!Array.isArray(caps.network.hosts) || caps.network.hosts.length === 0) {
        errors.push("capabilities.network.hosts must be a non-empty array.");
      }
      if (!Array.isArray(caps.network.methods) || caps.network.methods.some((m) => !HTTP_METHODS.has(m))) {
        errors.push("capabilities.network.methods must contain valid HTTP verbs.");
      }
      if (typeof caps.network.allowLocalNetwork !== "boolean") {
        errors.push("capabilities.network.allowLocalNetwork must be a boolean.");
      }
    }
    if (!CLIPBOARD_SCOPES.has(caps.clipboard)) {
      errors.push("capabilities.clipboard must be 'none', 'write-only', or 'read-write'.");
    }
    if (!FILESYSTEM_SCOPES.has(caps.filesystem)) {
      errors.push("capabilities.filesystem must be 'none', 'picker', or 'scoped-read'.");
    }
    if (caps.shell !== "none" && !(typeof caps.shell === "object" && Array.isArray(caps.shell?.binaries))) {
      errors.push("capabilities.shell must be 'none' or { binaries: [...] }.");
    }
    if (typeof caps.notifications !== "boolean") {
      errors.push("capabilities.notifications must be a boolean.");
    }
  }

  // Preferences: every secret preference must be backed by capabilities.keychain.keys
  const keychainKeys = new Set(caps?.keychain?.keys ?? []);
  if (!Array.isArray(manifest.preferences)) {
    errors.push("preferences must be an array.");
  } else {
    for (const pref of manifest.preferences) {
      if (!pref.name || !pref.title || !PREF_TYPES.has(pref.type)) {
        errors.push(`Invalid preference definition: ${JSON.stringify(pref?.name)}`);
      }
      if (pref.type === "secret") {
        if (!keychainKeys.has(pref.name)) {
          errors.push(`Secret preference "${pref.name}" must be listed in capabilities.keychain.keys.`);
        }
        if ("default" in pref && pref.default) {
          errors.push(`Secret preference "${pref.name}" must never embed a hardcoded default secret.`);
        }
      }
    }
  }

  // Commands
  if (!Array.isArray(manifest.commands) || manifest.commands.length === 0) {
    errors.push("commands must be a non-empty array.");
  } else {
    const seenNames = new Set();
    for (const cmd of manifest.commands) {
      if (typeof cmd.name !== "string" || !/^[a-z0-9-]+$/.test(cmd.name)) {
        errors.push(`Invalid command name "${cmd.name}".`);
      }
      if (seenNames.has(cmd.name)) {
        errors.push(`Duplicate command name "${cmd.name}".`);
      }
      seenNames.add(cmd.name);
      if (typeof cmd.title !== "string" || !cmd.title.trim()) {
        errors.push(`Command "${cmd.name}" requires a title.`);
      }
      if (!COMMAND_MODES.has(cmd.mode)) {
        errors.push(`Command "${cmd.name}" has unsupported mode "${cmd.mode}".`);
      }
      if (cmd.mode === "menu-bar" && !cmd.interval) {
        errors.push(`Menu-bar command "${cmd.name}" should declare a refresh interval.`);
      }
    }
  }

  return { valid: errors.length === 0, errors };
}
