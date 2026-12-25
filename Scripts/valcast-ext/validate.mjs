// Validator for Native Valcast Extensions (`valcast-extension.json`, apiVersion: 1)
// and the `ValcastExtensionWire` v1 protocol defined in `docs/native-extensions-rfc.md`.

import { existsSync, readFileSync, statSync } from "node:fs";
import { dirname, isAbsolute, join, normalize, resolve } from "node:path";

export const SUPPORTED_API_VERSION = 1;
export const MAX_WIRE_FRAME_BYTES = 4 * 1024 * 1024; // 4 MiB (RFC §4.3)

const TOP_LEVEL_KEYS = new Set([
  "$schema",
  "apiVersion",
  "id",
  "name",
  "version",
  "minValcastVersion",
  "description",
  "author",
  "license",
  "icon",
  "runtime",
  "capabilities",
  "preferences",
  "commands",
]);

const ALLOWED_CAPABILITIES = new Set([
  "network",
  "keychain",
  "clipboard",
  "filesystem",
  "shell",
  "notifications",
  "valcast",
]);

const DISALLOWED_CAPABILITY_REASONS = {
  ai: "Extensions cannot access Valcast's built-in AI providers or credits (docs/not-planned.md).",
  valcastAI: "Extensions cannot access Valcast's built-in AI providers or credits (docs/not-planned.md).",
  accessibility: "Extensions never inherit Valcast's Accessibility TCC grant (RFC §4.1).",
  screenRecording: "Extensions never inherit Valcast's Screen Recording TCC grant (RFC §4.1).",
  fullDiskAccess: "Unrestricted filesystem access is disallowed; use 'picker' or 'scoped-read' (RFC §6.1).",
  contacts: "Extensions never inherit Valcast's Contacts TCC grant (RFC §4.1).",
  calendar: "Extensions never inherit Valcast's Calendar TCC grant (RFC §4.1).",
  keystroke: "Extensions cannot request global keystroke listening (AGENTS.md).",
  processRole: "Native extensions must never launch as a Valcast ProcessRole (RFC §2).",
  dylib: "In-process dynamic libraries are disallowed; use 'swift-process' or 'js-worker' (RFC §1).",
};

const ALLOWED_VALCAST_BRIDGE_FLAGS = new Set(["quickLook", "sendToShelf", "readCurrencyRates"]);
const ALLOWED_HTTP_METHODS = new Set(["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE"]);
const ALLOWED_CLIPBOARD_MODES = new Set(["none", "write-only", "read-write"]);
const ALLOWED_FILESYSTEM_MODES = new Set(["none", "picker", "scoped-read"]);
const ALLOWED_ARCHITECTURES = new Set(["arm64", "x86_64"]);
const ALLOWED_RUNTIME_KINDS = new Set(["swift-process", "js-worker"]);
const ALLOWED_PREFERENCE_TYPES = new Set(["textfield", "secret", "checkbox", "dropdown", "file", "directory"]);
const ALLOWED_COMMAND_MODES = new Set(["view", "no-view", "menu-bar", "shelf-action", "notch-status"]);
const PHASE_2_COMMAND_MODES = new Set(["shelf-action", "notch-status"]);
const ALLOWED_ARGUMENT_TYPES = new Set(["text", "password", "dropdown"]);

const DISALLOWED_SHELL_BINARIES = new Set([
  "/bin/sh",
  "/bin/bash",
  "/bin/zsh",
  "/bin/dash",
  "/bin/csh",
  "/bin/tcsh",
  "/bin/ksh",
  "/usr/bin/sh",
  "/usr/bin/bash",
  "/usr/bin/zsh",
  "/usr/bin/env",
]);

const RESERVED_EXTENSION_IDS = new Set([
  "com.rovapin.valcast",
  "com.rovapin.valcast.dev",
  "com.rovapin.valcast.beta",
]);

const REVERSE_DNS_RE = /^[a-z][a-z0-9-]*(?:\.[a-z0-9][a-z0-9-]*){2,}$/;
const SEMVER_RE = /^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/;
const SLUG_RE = /^[a-z0-9][a-z0-9-]{0,63}$/;
const IDENT_RE = /^[A-Za-z_][A-Za-z0-9_-]{0,63}$/;
const KEYCHAIN_KEY_RE = /^[A-Za-z0-9._-]{1,64}$/;
const INTERVAL_RE = /^(\d+)([smhd])$/;
const HOSTNAME_RE = /^(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/i;
const IPV4_RE = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/;

const RENDER_NODE_TYPES = new Set([
  "#text",
  "__screen",
  "List",
  "List.Section",
  "List.Item",
  "List.Item.Detail",
  "List.EmptyView",
  "List.Dropdown",
  "List.Dropdown.Section",
  "List.Dropdown.Item",
  "Grid",
  "Grid.Section",
  "Grid.Item",
  "Grid.EmptyView",
  "Grid.Dropdown",
  "Grid.Dropdown.Section",
  "Grid.Dropdown.Item",
  "Detail",
  "Detail.Metadata",
  "Detail.Metadata.Label",
  "Detail.Metadata.Link",
  "Detail.Metadata.Separator",
  "Detail.Metadata.TagList",
  "Detail.Metadata.TagList.Item",
  "Form",
  "Form.TextField",
  "Form.PasswordField",
  "Form.TextArea",
  "Form.Checkbox",
  "Form.DatePicker",
  "Form.Dropdown",
  "Form.Dropdown.Section",
  "Form.Dropdown.Item",
  "Form.TagPicker",
  "Form.TagPicker.Item",
  "Form.FilePicker",
  "Form.Separator",
  "Form.Description",
  "Form.LinkAccessory",
  "ActionPanel",
  "ActionPanel.Section",
  "ActionPanel.Submenu",
  "Action",
  "Action.CopyToClipboard",
  "Action.OpenInBrowser",
  "Action.Paste",
  "Action.Push",
  "Action.SubmitForm",
  "Action.QuickLook",
  "Action.SendToShelf",
  "MenuBarExtra",
  "MenuBarExtra.Section",
  "MenuBarExtra.Submenu",
  "MenuBarExtra.Item",
  "MenuBarExtra.Separator",
]);

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function isSafeRelativePath(value) {
  if (typeof value !== "string" || value.length === 0 || value.includes("\0")) return false;
  if (isAbsolute(value) || value.startsWith("~") || value.includes("\\")) return false;
  const segments = value.split("/");
  if (segments.some((segment) => segment === "" || segment === "." || segment === "..")) return false;
  const normalized = normalize(value);
  return !normalized.startsWith("..") && !isAbsolute(normalized);
}

function parseIntervalSeconds(text) {
  const match = INTERVAL_RE.exec(String(text));
  if (!match) return null;
  const amount = Number(match[1]);
  const unit = match[2];
  const scale = { s: 1, m: 60, h: 3600, d: 86400 }[unit];
  return amount * scale;
}

function isPrivateIPv4Octets(a, b, c, d) {
  if ([a, b, c, d].some((octet) => octet < 0 || octet > 255)) return true;
  if (a === 0 || a === 10 || a === 127) return true;
  if (a === 169 && b === 254) return true;
  if (a === 172 && b >= 16 && b <= 31) return true;
  if (a === 192 && b === 168) return true;
  if (a === 100 && b >= 64 && b <= 127) return true; // CGNAT
  return false;
}

export function isLocalOrPrivateHost(hostname) {
  const host = String(hostname).toLowerCase().replace(/^\[|\]$/g, "").split("%")[0];
  if (host === "localhost" || host.endsWith(".localhost") || host.endsWith(".local")) return true;

  if (host.includes(":")) {
    if (host === "::" || host === "::1" || /^(?:0+:){6,7}0*[01]$/.test(host)) return true;
    if (/^fe[89ab][0-9a-f]:/.test(host)) return true; // link-local fe80::/10
    if (/^f[cd][0-9a-f]{2}:/.test(host)) return true; // ULA fc00::/7
    const mappedDotted = /^(?:::|(?:0+:){5})ffff:(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(host);
    if (mappedDotted) return isPrivateIPv4Octets(...mappedDotted.slice(1).map(Number));
    const mappedHex = /^(?:::|(?:0+:){5})ffff:([0-9a-f]{1,4}):([0-9a-f]{1,4})$/.exec(host);
    if (mappedHex) {
      const hi = parseInt(mappedHex[1], 16);
      const lo = parseInt(mappedHex[2], 16);
      return isPrivateIPv4Octets(hi >> 8, hi & 0xff, lo >> 8, lo & 0xff);
    }
    return false;
  }

  const ipv4 = IPV4_RE.exec(host);
  if (!ipv4) return false;
  return isPrivateIPv4Octets(...ipv4.slice(1).map(Number));
}

function isValidNetworkHost(host, allowLocalNetwork) {
  if (typeof host !== "string" || host.length === 0) return { ok: false, reason: "Host must be a non-empty string." };
  if (host.includes("*") || host.includes("?")) {
    return { ok: false, reason: `Wildcard host '${host}' is disallowed; enumerate exact hostnames (RFC §6.1).` };
  }
  if (/[:/?#@\s\\]/.test(host) && !host.startsWith("[")) {
    return { ok: false, reason: `Host '${host}' must be a bare hostname without scheme, port, credentials, or path.` };
  }
  if (host === "0.0.0.0" || host === "::" || host === "[::]") {
    return { ok: false, reason: `Unspecified address '${host}' is disallowed.` };
  }
  const isPrivate = isLocalOrPrivateHost(host);
  if (isPrivate && !allowLocalNetwork) {
    return {
      ok: false,
      reason: `Private/loopback/local host '${host}' is blocked unless capabilities.network.allowLocalNetwork is true (RFC §6.1).`,
    };
  }
  if (host.toLowerCase() === "localhost" && allowLocalNetwork) return { ok: true };
  if (IPV4_RE.test(host)) {
    const octets = host.split(".").map(Number);
    if (octets.some((o) => o > 255)) return { ok: false, reason: `Invalid IPv4 address '${host}'.` };
    return { ok: true };
  }
  if (!HOSTNAME_RE.test(host)) {
    return { ok: false, reason: `Invalid hostname '${host}'.` };
  }
  return { ok: true };
}

/**
 * Validates a `valcast-extension.json` object against RFC `apiVersion: 1`.
 */
export function validateManifest(manifest, options = {}) {
  const errors = [];
  const warnings = [];
  const addError = (path, message, code = "INVALID_MANIFEST") => errors.push({ path, message, code });
  const addWarning = (path, message, code = "MANIFEST_WARNING") => warnings.push({ path, message, code });

  if (!isPlainObject(manifest)) {
    addError("$", "Manifest must be a JSON object.", "INVALID_ROOT");
    return { ok: false, errors, warnings, capabilitySummary: null };
  }

  for (const key of Object.keys(manifest)) {
    if (!TOP_LEVEL_KEYS.has(key)) {
      addError(key, `Unknown top-level manifest field '${key}'.`, "UNKNOWN_FIELD");
    }
  }

  // apiVersion
  if (manifest.apiVersion !== SUPPORTED_API_VERSION) {
    addError(
      "apiVersion",
      `Unsupported apiVersion '${manifest.apiVersion}'; expected ${SUPPORTED_API_VERSION}.`,
      "UNSUPPORTED_API_VERSION",
    );
  }

  // id (reverse-DNS)
  if (typeof manifest.id !== "string" || !REVERSE_DNS_RE.test(manifest.id) || manifest.id.length > 128) {
    addError(
      "id",
      "Manifest 'id' must be a lowercase reverse-DNS identifier with at least 3 segments (e.g. 'com.example.my-ext').",
      "INVALID_ID",
    );
  } else if (
    RESERVED_EXTENSION_IDS.has(manifest.id) ||
    manifest.id.startsWith("com.rovapin.valcast.")
  ) {
    addError(
      "id",
      `Manifest 'id' '${manifest.id}' uses the reserved Valcast bundle namespace.`,
      "RESERVED_ID",
    );
  }

  // name
  if (typeof manifest.name !== "string" || manifest.name.trim().length === 0 || manifest.name.length > 80) {
    addError("name", "Manifest 'name' must be a non-empty string (max 80 characters).", "INVALID_NAME");
  }

  // version
  if (typeof manifest.version !== "string" || !SEMVER_RE.test(manifest.version)) {
    addError("version", "Manifest 'version' must be a valid semver string (e.g. '1.0.0').", "INVALID_VERSION");
  }

  // minValcastVersion
  if (manifest.minValcastVersion !== undefined) {
    if (typeof manifest.minValcastVersion !== "string" || !SEMVER_RE.test(manifest.minValcastVersion)) {
      addError(
        "minValcastVersion",
        "Manifest 'minValcastVersion' must be a valid semver string.",
        "INVALID_MIN_VERSION",
      );
    }
  }

  // author
  if (manifest.author !== undefined) {
    if (!isPlainObject(manifest.author) || typeof manifest.author.name !== "string" || !manifest.author.name.trim()) {
      addError("author", "Manifest 'author' must be an object with a non-empty 'name'.", "INVALID_AUTHOR");
    } else if (manifest.author.url !== undefined) {
      let validUrl = false;
      try {
        const parsed = new URL(manifest.author.url);
        validUrl = parsed.protocol === "https:";
      } catch {
        validUrl = false;
      }
      if (!validUrl) {
        addError("author.url", "Manifest 'author.url' must be a valid https:// URL.", "INVALID_AUTHOR_URL");
      }
    }
  }

  // icon
  if (manifest.icon !== undefined) {
    if (!isPlainObject(manifest.icon)) {
      addError("icon", "Manifest 'icon' must be an object.", "INVALID_ICON");
    } else if (manifest.icon.asset !== undefined && !isSafeRelativePath(manifest.icon.asset)) {
      addError(
        "icon.asset",
        "Manifest 'icon.asset' must be a safe relative path within the extension bundle.",
        "INVALID_PATH",
      );
    }
  }

  // runtime
  validateRuntime(manifest.runtime, addError, addWarning);

  // capabilities (required, default-deny)
  const capabilitySummary = validateCapabilities(manifest.capabilities, addError, addWarning);

  // preferences
  const secretPrefNames = [];
  if (manifest.preferences !== undefined) {
    validatePreferences(manifest.preferences, "preferences", addError, secretPrefNames);
  }

  // commands
  validateCommands(manifest.commands, addError, addWarning, secretPrefNames);

  // Cross-check secret preferences against keychain capability
  const keychainKeys = new Set(capabilitySummary?.keychainKeys ?? []);
  if (secretPrefNames.length > 0 && keychainKeys.size === 0) {
    addError(
      "capabilities.keychain",
      `Secret preference(s) [${secretPrefNames.join(", ")}] require 'capabilities.keychain.keys' to be declared (RFC §3.2 & §6.1).`,
      "SECRET_WITHOUT_KEYCHAIN",
    );
  } else {
    for (const secretName of secretPrefNames) {
      if (!keychainKeys.has(secretName)) {
        addWarning(
          "capabilities.keychain.keys",
          `Secret preference '${secretName}' does not match an identically named key in capabilities.keychain.keys (verify intentional OAuth/token key mapping).`,
          "SECRET_KEY_NAME_MISMATCH",
        );
      }
    }
  }

  // Optional on-disk checks when validating a bundle directory
  if (options.baseDir && options.checkFiles) {
    const baseDir = resolve(options.baseDir);
    if (manifest.runtime?.entrypoint && isSafeRelativePath(manifest.runtime.entrypoint)) {
      const entryPath = join(baseDir, manifest.runtime.entrypoint);
      if (!existsSync(entryPath) || !statSync(entryPath).isFile()) {
        addError(
          "runtime.entrypoint",
          `Declared entrypoint file '${manifest.runtime.entrypoint}' does not exist in bundle directory.`,
          "MISSING_ENTRYPOINT",
        );
      }
    }
    if (manifest.icon?.asset && isSafeRelativePath(manifest.icon.asset)) {
      const assetPath = join(baseDir, manifest.icon.asset);
      if (!existsSync(assetPath) || !statSync(assetPath).isFile()) {
        addError(
          "icon.asset",
          `Declared icon asset '${manifest.icon.asset}' does not exist in bundle directory.`,
          "MISSING_ASSET",
        );
      }
    }
  }

  const ok = errors.length === 0 && (!options.strict || warnings.length === 0);
  return { ok, errors, warnings, capabilitySummary };
}

function validateRuntime(runtime, addError, addWarning) {
  if (!isPlainObject(runtime)) {
    addError("runtime", "Manifest 'runtime' must be an object.", "INVALID_RUNTIME");
    return;
  }

  if (!ALLOWED_RUNTIME_KINDS.has(runtime.kind)) {
    addError(
      "runtime.kind",
      `Unsupported runtime.kind '${runtime.kind}'; must be 'swift-process' or 'js-worker' (in-process dylibs and ProcessRoles are disallowed).`,
      "DISALLOWED_RUNTIME_KIND",
    );
  }

  if (!isSafeRelativePath(runtime.entrypoint)) {
    addError(
      "runtime.entrypoint",
      "Manifest 'runtime.entrypoint' must be a safe relative path (no leading '/', no '..').",
      "INVALID_ENTRYPOINT",
    );
  } else if (runtime.kind === "js-worker" && !/\.(?:m?js|cjs)$/.test(runtime.entrypoint)) {
    addError(
      "runtime.entrypoint",
      "A 'js-worker' runtime entrypoint must end in '.js', '.mjs', or '.cjs'.",
      "INVALID_JS_ENTRYPOINT",
    );
  }

  if (runtime.kind === "swift-process") {
    if (!Array.isArray(runtime.architectures) || runtime.architectures.length === 0) {
      addError(
        "runtime.architectures",
        "A 'swift-process' runtime must declare non-empty 'architectures' (e.g. ['arm64', 'x86_64']).",
        "INVALID_ARCHITECTURES",
      );
    } else {
      const seen = new Set();
      for (const arch of runtime.architectures) {
        if (!ALLOWED_ARCHITECTURES.has(arch)) {
          addError(
            "runtime.architectures",
            `Unsupported architecture '${arch}'; allowed values are 'arm64' and 'x86_64'.`,
            "INVALID_ARCHITECTURES",
          );
        } else if (seen.has(arch)) {
          addError("runtime.architectures", `Duplicate architecture '${arch}'.`, "DUPLICATE_ARCHITECTURE");
        }
        seen.add(arch);
      }
      if (!seen.has("arm64") || !seen.has("x86_64")) {
        addWarning(
          "runtime.architectures",
          "Single-architecture 'swift-process' binary declared; universal ['arm64', 'x86_64'] binaries are recommended (RFC §10.2).",
          "NON_UNIVERSAL_BINARY",
        );
      }
    }
  }

  if (runtime.idleTimeoutSeconds !== undefined) {
    if (
      typeof runtime.idleTimeoutSeconds !== "number" ||
      !Number.isFinite(runtime.idleTimeoutSeconds) ||
      runtime.idleTimeoutSeconds < 0 ||
      runtime.idleTimeoutSeconds > 30
    ) {
      addError(
        "runtime.idleTimeoutSeconds",
        "Manifest 'runtime.idleTimeoutSeconds' must be a number between 0 and 30 (RFC §7.2).",
        "INVALID_IDLE_TIMEOUT",
      );
    }
  }
}

function validateCapabilities(capabilities, addError, addWarning) {
  const summary = {
    networkHosts: [],
    networkMethods: [],
    allowLocalNetwork: false,
    keychainKeys: [],
    clipboard: "none",
    filesystem: "none",
    shellBinaries: [],
    notifications: false,
    valcast: {},
  };

  if (!isPlainObject(capabilities)) {
    addError(
      "capabilities",
      "Manifest 'capabilities' object is required for every native extension (default-deny policy, RFC §3.2 & §6).",
      "MISSING_CAPABILITIES",
    );
    return summary;
  }

  for (const key of Object.keys(capabilities)) {
    if (!ALLOWED_CAPABILITIES.has(key)) {
      const reason =
        DISALLOWED_CAPABILITY_REASONS[key] ??
        `Unknown or disallowed capability '${key}' (default-deny catalog, RFC §6.1).`;
      addError(`capabilities.${key}`, reason, "DISALLOWED_CAPABILITY");
    }
  }

  // network
  if (capabilities.network !== undefined && capabilities.network !== "none") {
    const net = capabilities.network;
    if (!isPlainObject(net)) {
      addError(
        "capabilities.network",
        "capabilities.network must be 'none' or an object { hosts, methods, allowLocalNetwork? }.",
        "INVALID_NETWORK_CAPABILITY",
      );
    } else {
      for (const k of Object.keys(net)) {
        if (!["hosts", "methods", "allowLocalNetwork"].includes(k)) {
          addError(`capabilities.network.${k}`, `Unknown network capability field '${k}'.`, "UNKNOWN_FIELD");
        }
      }
      if (net.allowLocalNetwork !== undefined && typeof net.allowLocalNetwork !== "boolean") {
        addError("capabilities.network.allowLocalNetwork", "allowLocalNetwork must be a boolean.", "INVALID_NETWORK_CAPABILITY");
      }
      const allowLocal = net.allowLocalNetwork === true;
      summary.allowLocalNetwork = allowLocal;

      if (!Array.isArray(net.hosts)) {
        addError("capabilities.network.hosts", "capabilities.network.hosts must be an array of exact hostnames.", "INVALID_NETWORK_HOSTS");
      } else {
        const seenHosts = new Set();
        for (const host of net.hosts) {
          const check = isValidNetworkHost(host, allowLocal);
          if (!check.ok) {
            addError("capabilities.network.hosts", check.reason, "INVALID_NETWORK_HOST");
          } else {
            const lower = host.toLowerCase();
            if (seenHosts.has(lower)) {
              addError("capabilities.network.hosts", `Duplicate network host '${host}'.`, "DUPLICATE_HOST");
            }
            seenHosts.add(lower);
          }
        }
        summary.networkHosts = [...seenHosts].sort();
      }

      if (!Array.isArray(net.methods)) {
        addError("capabilities.network.methods", "capabilities.network.methods must be an array of HTTP methods.", "INVALID_NETWORK_METHODS");
      } else {
        const seenMethods = new Set();
        for (const method of net.methods) {
          if (typeof method !== "string" || !ALLOWED_HTTP_METHODS.has(method)) {
            addError(
              "capabilities.network.methods",
              `Disallowed or invalid HTTP method '${method}'; allowed: ${[...ALLOWED_HTTP_METHODS].join(", ")}.`,
              "INVALID_HTTP_METHOD",
            );
          } else if (seenMethods.has(method)) {
            addError("capabilities.network.methods", `Duplicate HTTP method '${method}'.`, "DUPLICATE_HTTP_METHOD");
          } else {
            seenMethods.add(method);
          }
        }
        summary.networkMethods = [...seenMethods].sort();
        if (summary.networkHosts.length > 0 && summary.networkMethods.length === 0) {
          addError(
            "capabilities.network.methods",
            "capabilities.network.methods must list at least one method when hosts are declared.",
            "EMPTY_NETWORK_METHODS",
          );
        }
      }
    }
  }

  // keychain
  if (capabilities.keychain !== undefined && capabilities.keychain !== "none") {
    const kc = capabilities.keychain;
    if (!isPlainObject(kc) || !Array.isArray(kc.keys)) {
      addError(
        "capabilities.keychain",
        "capabilities.keychain must be 'none' or { keys: string[] }.",
        "INVALID_KEYCHAIN_CAPABILITY",
      );
    } else {
      const seenKeys = new Set();
      for (const key of kc.keys) {
        if (typeof key !== "string" || !KEYCHAIN_KEY_RE.test(key) || key.includes("*")) {
          addError(
            "capabilities.keychain.keys",
            `Invalid or wildcard keychain key '${key}'; keys must match ${KEYCHAIN_KEY_RE}.`,
            "INVALID_KEYCHAIN_KEY",
          );
        } else if (seenKeys.has(key)) {
          addError("capabilities.keychain.keys", `Duplicate keychain key '${key}'.`, "DUPLICATE_KEYCHAIN_KEY");
        } else {
          seenKeys.add(key);
        }
      }
      summary.keychainKeys = [...seenKeys].sort();
    }
  }

  // clipboard
  if (capabilities.clipboard !== undefined) {
    if (!ALLOWED_CLIPBOARD_MODES.has(capabilities.clipboard)) {
      addError(
        "capabilities.clipboard",
        `Invalid clipboard capability '${capabilities.clipboard}'; allowed: none, write-only, read-write.`,
        "INVALID_CLIPBOARD_CAPABILITY",
      );
    } else {
      summary.clipboard = capabilities.clipboard;
      if (capabilities.clipboard === "read-write") {
        addWarning(
          "capabilities.clipboard",
          "Clipboard 'read-write' allows observing user clipboard contents and triggers elevated consent (RFC §6.1).",
          "ELEVATED_CLIPBOARD_CONSENT",
        );
      }
    }
  }

  // filesystem
  if (capabilities.filesystem !== undefined) {
    if (!ALLOWED_FILESYSTEM_MODES.has(capabilities.filesystem)) {
      addError(
        "capabilities.filesystem",
        `Disallowed filesystem capability '${capabilities.filesystem}'; allowed: none, picker, scoped-read (unrestricted paths are forbidden, RFC §6.1).`,
        "DISALLOWED_FILESYSTEM_CAPABILITY",
      );
    } else {
      summary.filesystem = capabilities.filesystem;
    }
  }

  // shell
  if (capabilities.shell !== undefined && capabilities.shell !== "none") {
    const shell = capabilities.shell;
    if (!isPlainObject(shell) || !Array.isArray(shell.binaries) || shell.binaries.length === 0) {
      addError(
        "capabilities.shell",
        "capabilities.shell must be 'none' or { binaries: ['/abs/path/to/bin'] } with at least one explicit binary.",
        "INVALID_SHELL_CAPABILITY",
      );
    } else {
      const seenBins = new Set();
      for (const bin of shell.binaries) {
        if (typeof bin !== "string" || !bin.startsWith("/") || bin.includes("*") || /\s/.test(bin) || bin.includes("..")) {
          addError(
            "capabilities.shell.binaries",
            `Shell binary '${bin}' must be a clean absolute path with no wildcards, whitespace, or '..' segments.`,
            "INVALID_SHELL_BINARY",
          );
          continue;
        }
        if (DISALLOWED_SHELL_BINARIES.has(bin)) {
          addError(
            "capabilities.shell.binaries",
            `Disallowed shell/interpreter binary '${bin}'; arbitrary shell execution is forbidden (RFC §6.1).`,
            "DISALLOWED_SHELL_INTERPRETER",
          );
          continue;
        }
        if (seenBins.has(bin)) {
          addError("capabilities.shell.binaries", `Duplicate shell binary '${bin}'.`, "DUPLICATE_SHELL_BINARY");
        }
        seenBins.add(bin);
      }
      summary.shellBinaries = [...seenBins].sort();
    }
  }

  // notifications
  if (capabilities.notifications !== undefined) {
    if (typeof capabilities.notifications !== "boolean") {
      addError("capabilities.notifications", "capabilities.notifications must be a boolean.", "INVALID_NOTIFICATIONS_CAPABILITY");
    } else {
      summary.notifications = capabilities.notifications;
    }
  }

  // valcast bridge
  if (capabilities.valcast !== undefined) {
    if (!isPlainObject(capabilities.valcast)) {
      addError("capabilities.valcast", "capabilities.valcast must be an object of boolean flags.", "INVALID_VALCAST_CAPABILITY");
    } else {
      for (const [flag, enabled] of Object.entries(capabilities.valcast)) {
        if (!ALLOWED_VALCAST_BRIDGE_FLAGS.has(flag)) {
          addError(
            `capabilities.valcast.${flag}`,
            `Disallowed Valcast bridge capability '${flag}'; allowed flags: ${[...ALLOWED_VALCAST_BRIDGE_FLAGS].join(", ")} (RFC §6.1).`,
            "DISALLOWED_VALCAST_CAPABILITY",
          );
        } else if (typeof enabled !== "boolean") {
          addError(`capabilities.valcast.${flag}`, `Valcast capability '${flag}' must be a boolean.`, "INVALID_VALCAST_CAPABILITY");
        } else if (enabled) {
          summary.valcast[flag] = true;
        }
      }
    }
  }

  return summary;
}

function validatePreferences(preferences, basePath, addError, secretPrefNames) {
  if (!Array.isArray(preferences)) {
    addError(basePath, `'${basePath}' must be an array.`, "INVALID_PREFERENCES");
    return;
  }
  const seenNames = new Set();
  preferences.forEach((pref, index) => {
    const p = `${basePath}[${index}]`;
    if (!isPlainObject(pref)) {
      addError(p, "Preference descriptor must be an object.", "INVALID_PREFERENCE");
      return;
    }
    if (typeof pref.name !== "string" || !IDENT_RE.test(pref.name)) {
      addError(`${p}.name`, `Invalid preference name '${pref.name}'.`, "INVALID_PREFERENCE_NAME");
    } else if (seenNames.has(pref.name)) {
      addError(`${p}.name`, `Duplicate preference name '${pref.name}'.`, "DUPLICATE_PREFERENCE");
    } else {
      seenNames.add(pref.name);
    }

    if (typeof pref.title !== "string" || !pref.title.trim()) {
      addError(`${p}.title`, "Preference must have a non-empty 'title'.", "INVALID_PREFERENCE_TITLE");
    }

    if (pref.type === "password") {
      addError(
        `${p}.type`,
        "Legacy preference type 'password' is disallowed in native extensions; use type 'secret' so credentials stay in macOS Keychain (RFC §3.2).",
        "LEGACY_PASSWORD_PREFERENCE",
      );
      return;
    }

    if (!ALLOWED_PREFERENCE_TYPES.has(pref.type)) {
      addError(
        `${p}.type`,
        `Unsupported preference type '${pref.type}'; allowed: ${[...ALLOWED_PREFERENCE_TYPES].join(", ")}.`,
        "INVALID_PREFERENCE_TYPE",
      );
      return;
    }

    if (pref.required !== undefined && typeof pref.required !== "boolean") {
      addError(`${p}.required`, "Preference 'required' must be a boolean.", "INVALID_PREFERENCE");
    }

    if (pref.type === "secret") {
      if (pref.default !== undefined) {
        addError(
          `${p}.default`,
          "Secret preferences must never declare a hardcoded 'default' value in the manifest.",
          "SECRET_DEFAULT_FORBIDDEN",
        );
      }
      if (typeof pref.name === "string") secretPrefNames.push(pref.name);
    }

    if (pref.type === "checkbox" && pref.default !== undefined && typeof pref.default !== "boolean") {
      addError(`${p}.default`, "Checkbox preference default must be a boolean.", "INVALID_PREFERENCE_DEFAULT");
    }

    if (pref.type === "dropdown") {
      if (!Array.isArray(pref.options) || pref.options.length === 0) {
        addError(`${p}.options`, "Dropdown preference must specify a non-empty 'options' array.", "INVALID_DROPDOWN_OPTIONS");
      } else {
        const values = new Set();
        pref.options.forEach((opt, optIdx) => {
          if (!isPlainObject(opt) || typeof opt.title !== "string" || !opt.title.trim() || typeof opt.value !== "string") {
            addError(`${p}.options[${optIdx}]`, "Dropdown option must have string 'title' and 'value'.", "INVALID_DROPDOWN_OPTION");
          } else {
            values.add(opt.value);
          }
        });
        if (pref.default !== undefined && !values.has(pref.default)) {
          addError(
            `${p}.default`,
            `Dropdown default '${pref.default}' does not match any declared option value.`,
            "INVALID_DROPDOWN_DEFAULT",
          );
        }
      }
    }
  });
}

function validateCommands(commands, addError, addWarning, secretPrefNames) {
  if (!Array.isArray(commands) || commands.length === 0) {
    addError("commands", "Manifest 'commands' must be a non-empty array.", "MISSING_COMMANDS");
    return;
  }

  const seenNames = new Set();
  commands.forEach((cmd, index) => {
    const p = `commands[${index}]`;
    if (!isPlainObject(cmd)) {
      addError(p, "Command descriptor must be an object.", "INVALID_COMMAND");
      return;
    }

    if (typeof cmd.name !== "string" || !SLUG_RE.test(cmd.name)) {
      addError(`${p}.name`, `Command name '${cmd.name}' must be a lowercase kebab-case slug.`, "INVALID_COMMAND_NAME");
    } else if (seenNames.has(cmd.name)) {
      addError(`${p}.name`, `Duplicate command name '${cmd.name}'.`, "DUPLICATE_COMMAND");
    } else {
      seenNames.add(cmd.name);
    }

    if (typeof cmd.title !== "string" || !cmd.title.trim()) {
      addError(`${p}.title`, "Command must have a non-empty 'title'.", "INVALID_COMMAND_TITLE");
    }

    if (!ALLOWED_COMMAND_MODES.has(cmd.mode)) {
      addError(
        `${p}.mode`,
        `Unsupported command mode '${cmd.mode}'; allowed: ${[...ALLOWED_COMMAND_MODES].join(", ")}.`,
        "INVALID_COMMAND_MODE",
      );
    } else if (PHASE_2_COMMAND_MODES.has(cmd.mode)) {
      addWarning(
        `${p}.mode`,
        `Command mode '${cmd.mode}' is a Phase 2 surface (RFC §3.2 #4).`,
        "PHASE_2_MODE",
      );
    }

    if (cmd.interval !== undefined) {
      if (cmd.mode !== "menu-bar" && cmd.mode !== "no-view") {
        addError(`${p}.interval`, `'interval' is only valid for 'menu-bar' or 'no-view' commands.`, "INVALID_INTERVAL_MODE");
      } else {
        const seconds = parseIntervalSeconds(cmd.interval);
        if (seconds === null) {
          addError(`${p}.interval`, `Invalid interval '${cmd.interval}'; expected <number><s|m|h|d> (e.g. '30m').`, "INVALID_INTERVAL");
        } else if (seconds < 10) {
          addError(`${p}.interval`, `Interval '${cmd.interval}' is below the 10-second minimum.`, "INTERVAL_TOO_SHORT");
        }
      }
    }

    if (cmd.disabledByDefault !== undefined && typeof cmd.disabledByDefault !== "boolean") {
      addError(`${p}.disabledByDefault`, "disabledByDefault must be a boolean.", "INVALID_COMMAND");
    }

    if (cmd.keywords !== undefined) {
      if (!Array.isArray(cmd.keywords) || cmd.keywords.some((kw) => typeof kw !== "string" || !kw.trim())) {
        addError(`${p}.keywords`, "Command 'keywords' must be an array of non-empty strings.", "INVALID_KEYWORDS");
      }
    }

    if (cmd.arguments !== undefined) {
      if (cmd.mode === "menu-bar") {
        addError(`${p}.arguments`, "'menu-bar' commands cannot declare launcher arguments.", "INVALID_ARGUMENTS_MODE");
      } else if (!Array.isArray(cmd.arguments)) {
        addError(`${p}.arguments`, "Command 'arguments' must be an array.", "INVALID_ARGUMENTS");
      } else {
        if (cmd.arguments.length > 3) {
          addError(`${p}.arguments`, "Commands may declare at most 3 inline launcher arguments.", "TOO_MANY_ARGUMENTS");
        }
        const seenArgs = new Set();
        cmd.arguments.forEach((arg, argIdx) => {
          const ap = `${p}.arguments[${argIdx}]`;
          if (!isPlainObject(arg)) {
            addError(ap, "Argument descriptor must be an object.", "INVALID_ARGUMENT");
            return;
          }
          if (typeof arg.name !== "string" || !IDENT_RE.test(arg.name)) {
            addError(`${ap}.name`, `Invalid argument name '${arg.name}'.`, "INVALID_ARGUMENT_NAME");
          } else if (seenArgs.has(arg.name)) {
            addError(`${ap}.name`, `Duplicate argument name '${arg.name}'.`, "DUPLICATE_ARGUMENT");
          } else {
            seenArgs.add(arg.name);
          }
          if (!ALLOWED_ARGUMENT_TYPES.has(arg.type)) {
            addError(`${ap}.type`, `Unsupported argument type '${arg.type}'.`, "INVALID_ARGUMENT_TYPE");
          }
          if (typeof arg.placeholder !== "string" || !arg.placeholder.trim()) {
            addError(`${ap}.placeholder`, "Argument must have a non-empty 'placeholder'.", "INVALID_ARGUMENT_PLACEHOLDER");
          }
          if (arg.required !== undefined && typeof arg.required !== "boolean") {
            addError(`${ap}.required`, "Argument 'required' must be a boolean.", "INVALID_ARGUMENT");
          }
        });
      }
    }

    if (cmd.preferences !== undefined) {
      validatePreferences(cmd.preferences, `${p}.preferences`, addError, secretPrefNames);
    }
  });
}

/**
 * Reads and validates a `valcast-extension.json` file (or directory containing one).
 */
export function validateManifestFile(targetPath, options = {}) {
  const resolved = resolve(targetPath);
  const manifestPath = existsSync(resolved) && statSync(resolved).isDirectory()
    ? join(resolved, "valcast-extension.json")
    : resolved;

  if (!existsSync(manifestPath)) {
    return {
      ok: false,
      manifestPath,
      errors: [{ path: "$", message: `Manifest file not found: ${manifestPath}`, code: "FILE_NOT_FOUND" }],
      warnings: [],
      capabilitySummary: null,
    };
  }

  let parsed;
  try {
    parsed = JSON.parse(readFileSync(manifestPath, "utf8"));
  } catch (error) {
    return {
      ok: false,
      manifestPath,
      errors: [{ path: "$", message: `Invalid JSON: ${error.message}`, code: "INVALID_JSON" }],
      warnings: [],
      capabilitySummary: null,
    };
  }

  const result = validateManifest(parsed, { ...options, baseDir: dirname(manifestPath) });
  return { ...result, manifestPath, manifest: parsed };
}

/**
 * Runtime host allowlist + redirect check (RFC §6.1).
 */
export function isHostAllowed(targetUrl, networkCapability, method = "GET") {
  if (!networkCapability || networkCapability === "none") {
    return { allowed: false, reason: "Extension does not declare network capability." };
  }
  let parsed;
  try {
    parsed = new URL(String(targetUrl));
  } catch {
    return { allowed: false, reason: `Invalid URL '${targetUrl}'.` };
  }
  const allowLocal = networkCapability.allowLocalNetwork === true;
  const host = parsed.hostname.toLowerCase();
  const isPrivate = isLocalOrPrivateHost(host);
  if (isPrivate && !allowLocal) {
    return { allowed: false, reason: `Host '${host}' is blocked as private/loopback/local network.` };
  }
  if (parsed.protocol !== "https:" && !(allowLocal && isPrivate && parsed.protocol === "http:")) {
    return {
      allowed: false,
      reason: `Disallowed URL scheme '${parsed.protocol}'; only https: is permitted for public hosts.`,
    };
  }
  const upperMethod = String(method).toUpperCase();
  const allowedMethods = new Set(networkCapability.methods ?? []);
  if (!allowedMethods.has(upperMethod)) {
    return { allowed: false, reason: `HTTP method '${upperMethod}' is not in declared allowlist.` };
  }
  const allowedHosts = new Set((networkCapability.hosts ?? []).map((h) => h.toLowerCase()));
  if (!allowedHosts.has(host)) {
    return { allowed: false, reason: `Host '${host}' is not in declared capabilities.network.hosts.` };
  }
  return { allowed: true };
}

/**
 * Computes capability diff between two versions of a manifest (RFC §3.2 #3 & §9 Phase 0).
 * Any added capability requires explicit user re-consent.
 */
export function diffCapabilities(previousManifest, nextManifest) {
  const prev = capabilityTokens(validateManifest(previousManifest).capabilitySummary);
  const next = capabilityTokens(validateManifest(nextManifest).capabilitySummary);
  const added = [...next].filter((token) => !prev.has(token)).sort();
  const removed = [...prev].filter((token) => !next.has(token)).sort();
  return { escalated: added.length > 0, added, removed };
}

function capabilityTokens(summary) {
  const tokens = new Set();
  if (!summary) return tokens;
  for (const host of summary.networkHosts) tokens.add(`network.host:${host}`);
  for (const method of summary.networkMethods) tokens.add(`network.method:${method}`);
  if (summary.allowLocalNetwork) tokens.add("network.allowLocalNetwork");
  for (const key of summary.keychainKeys) tokens.add(`keychain:${key}`);
  if (summary.clipboard === "write-only") tokens.add("clipboard:write");
  if (summary.clipboard === "read-write") {
    tokens.add("clipboard:write");
    tokens.add("clipboard:read");
  }
  if (summary.filesystem !== "none") tokens.add(`filesystem:${summary.filesystem}`);
  for (const bin of summary.shellBinaries) tokens.add(`shell:${bin}`);
  if (summary.notifications) tokens.add("notifications");
  for (const [flag, enabled] of Object.entries(summary.valcast)) {
    if (enabled) tokens.add(`valcast:${flag}`);
  }
  return tokens;
}

// ─── ValcastExtensionWire v1 validation & framing (RFC §4.3 & §5) ───

export function encodeWireFrame(message, maxFrameBytes = MAX_WIRE_FRAME_BYTES) {
  const body = Buffer.from(JSON.stringify(message), "utf8");
  if (body.length > maxFrameBytes) {
    throw new RangeError(`Wire frame (${body.length} bytes) exceeds maximum of ${maxFrameBytes} bytes.`);
  }
  const header = Buffer.alloc(4);
  header.writeUInt32BE(body.length, 0);
  return Buffer.concat([header, body]);
}

export function decodeWireFrames(buffer, { maxFrameBytes = MAX_WIRE_FRAME_BYTES } = {}) {
  const data = Buffer.isBuffer(buffer) ? buffer : Buffer.from(buffer);
  const messages = [];
  let offset = 0;
  while (offset < data.length) {
    if (offset + 4 > data.length) {
      throw new RangeError("Truncated wire frame header.");
    }
    const length = data.readUInt32BE(offset);
    offset += 4;
    if (length === 0 || length > maxFrameBytes) {
      throw new RangeError(`Wire frame length ${length} outside allowed bounds (1..${maxFrameBytes}).`);
    }
    if (offset + length > data.length) {
      throw new RangeError("Truncated wire frame payload.");
    }
    const json = data.subarray(offset, offset + length).toString("utf8");
    messages.push(JSON.parse(json));
    offset += length;
  }
  return messages;
}

function validateRenderNode(node, path, addError) {
  if (!isPlainObject(node)) {
    addError(path, "RenderNode must be an object.", "INVALID_RENDER_NODE");
    return;
  }
  if (typeof node.type !== "string" || !RENDER_NODE_TYPES.has(node.type)) {
    addError(`${path}.type`, `Unsupported RenderNode type '${node.type}'.`, "UNSUPPORTED_RENDER_NODE_TYPE");
    return;
  }
  if (node.type === "#text") {
    if (typeof node.text !== "string") {
      addError(`${path}.text`, "#text node must have string 'text'.", "INVALID_RENDER_NODE");
    }
    return;
  }
  if (node.props !== undefined && !isPlainObject(node.props)) {
    addError(`${path}.props`, "RenderNode 'props' must be an object.", "INVALID_RENDER_NODE");
  } else if (node.props) {
    for (const [k, v] of Object.entries(node.props)) {
      if (isPlainObject(v) && typeof v.type === "string" && RENDER_NODE_TYPES.has(v.type)) {
        validateRenderNode(v, `${path}.props.${k}`, addError);
      }
    }
  }
  if (node.children !== undefined) {
    if (!Array.isArray(node.children)) {
      addError(`${path}.children`, "RenderNode 'children' must be an array.", "INVALID_RENDER_NODE");
    } else {
      node.children.forEach((child, idx) => validateRenderNode(child, `${path}.children[${idx}]`, addError));
    }
  }
}

export function validateWireMessage(message, direction = "auto") {
  const errors = [];
  const addError = (path, messageText, code = "INVALID_WIRE_MESSAGE") =>
    errors.push({ path, message: messageText, code });

  if (!isPlainObject(message) || typeof message.type !== "string") {
    addError("$", "Wire message must be an object with a string 'type'.", "INVALID_WIRE_ENVELOPE");
    return { ok: false, errors };
  }

  const hostTypes = new Set(["launch", "searchTextChanged", "dispatch", "popNavigation", "hostReply", "shutdown"]);
  const extTypes = new Set(["ready", "render", "hostRequest", "complete", "error"]);

  const resolvedDirection =
    direction === "auto"
      ? hostTypes.has(message.type)
        ? "host-to-extension"
        : extTypes.has(message.type)
          ? "extension-to-host"
          : "unknown"
      : direction;

  if (resolvedDirection === "host-to-extension" && !hostTypes.has(message.type)) {
    addError("type", `Message type '${message.type}' is not a valid HostToExtension message.`, "INVALID_WIRE_TYPE");
    return { ok: false, errors };
  }
  if (resolvedDirection === "extension-to-host" && !extTypes.has(message.type)) {
    addError("type", `Message type '${message.type}' is not a valid ExtensionToHost message.`, "INVALID_WIRE_TYPE");
    return { ok: false, errors };
  }
  if (resolvedDirection === "unknown") {
    addError("type", `Unknown wire message type '${message.type}'.`, "INVALID_WIRE_TYPE");
    return { ok: false, errors };
  }

  switch (message.type) {
    case "launch":
      if (typeof message.sessionId !== "string" || !message.sessionId) addError("sessionId", "launch requires string 'sessionId'.");
      if (typeof message.command !== "string" || !SLUG_RE.test(message.command)) addError("command", "launch requires slug 'command'.");
      if (!["userInitiated", "background"].includes(message.launchType)) addError("launchType", "launchType must be 'userInitiated' or 'background'.");
      if (!isPlainObject(message.arguments)) addError("arguments", "launch requires object 'arguments'.");
      if (!isPlainObject(message.preferences)) addError("preferences", "launch requires object 'preferences'.");
      if (!["dark", "light"].includes(message.appearance)) addError("appearance", "appearance must be 'dark' or 'light'.");
      if (typeof message.locale !== "string" || !message.locale) addError("locale", "launch requires string 'locale'.");
      break;
    case "searchTextChanged":
      if (typeof message.sessionId !== "string" || !message.sessionId) addError("sessionId", "searchTextChanged requires string 'sessionId'.");
      if (typeof message.text !== "string") addError("text", "searchTextChanged requires string 'text'.");
      break;
    case "dispatch":
      if (typeof message.sessionId !== "string" || !message.sessionId) addError("sessionId", "dispatch requires string 'sessionId'.");
      if (typeof message.handlerId !== "string" || !message.handlerId) addError("handlerId", "dispatch requires string 'handlerId'.");
      if (!Array.isArray(message.args)) addError("args", "dispatch requires array 'args'.");
      break;
    case "popNavigation":
      if (typeof message.sessionId !== "string" || !message.sessionId) addError("sessionId", "popNavigation requires string 'sessionId'.");
      break;
    case "hostReply":
      if (typeof message.requestId !== "string" || !message.requestId) addError("requestId", "hostReply requires string 'requestId'.");
      if (typeof message.ok !== "boolean") addError("ok", "hostReply requires boolean 'ok'.");
      if (message.ok === false && (typeof message.error !== "string" || !message.error)) {
        addError("error", "Failed hostReply requires non-empty string 'error'.");
      }
      break;
    case "shutdown":
      if (typeof message.reason !== "string" || !message.reason) addError("reason", "shutdown requires non-empty string 'reason'.");
      break;
    case "ready":
      if (message.apiVersion !== SUPPORTED_API_VERSION) addError("apiVersion", `ready requires apiVersion: ${SUPPORTED_API_VERSION}.`);
      if (typeof message.extensionVersion !== "string" || !SEMVER_RE.test(message.extensionVersion)) {
        addError("extensionVersion", "ready requires semver 'extensionVersion'.");
      }
      break;
    case "render":
      if (typeof message.sessionId !== "string" || !message.sessionId) addError("sessionId", "render requires string 'sessionId'.");
      if (!Number.isInteger(message.revision) || message.revision < 0) addError("revision", "render requires non-negative integer 'revision'.");
      validateRenderNode(message.root, "root", addError);
      break;
    case "hostRequest":
      if (typeof message.requestId !== "string" || !message.requestId) addError("requestId", "hostRequest requires string 'requestId'.");
      if (typeof message.sessionId !== "string" || !message.sessionId) addError("sessionId", "hostRequest requires string 'sessionId'.");
      if (typeof message.method !== "string" || !/^[a-z][a-z0-9]*\.[a-zA-Z0-9]+$/.test(message.method)) {
        addError("method", "hostRequest requires namespaced method (e.g. 'http.fetch').");
      }
      if (!isPlainObject(message.params)) addError("params", "hostRequest requires object 'params'.");
      break;
    case "complete":
      if (typeof message.sessionId !== "string" || !message.sessionId) addError("sessionId", "complete requires string 'sessionId'.");
      if (message.hud !== undefined && typeof message.hud !== "string") addError("hud", "complete 'hud' must be a string.");
      if (message.closePalette !== undefined && typeof message.closePalette !== "boolean") {
        addError("closePalette", "complete 'closePalette' must be a boolean.");
      }
      break;
    case "error":
      if (typeof message.sessionId !== "string" || !message.sessionId) addError("sessionId", "error requires string 'sessionId'.");
      if (typeof message.message !== "string" || !message.message) addError("message", "error requires non-empty string 'message'.");
      if (typeof message.recoverable !== "boolean") addError("recoverable", "error requires boolean 'recoverable'.");
      break;
  }

  return { ok: errors.length === 0, errors };
}
