#!/usr/bin/env node
// Zero-dependency CLI for validating and scaffolding Native Valcast Extensions (apiVersion: 1).
//
// Usage:
//   node Scripts/valcast-ext/cli.mjs validate <manifest-or-dir> [--strict] [--check-files] [--json]
//   node Scripts/valcast-ext/cli.mjs validate-wire <json-file> [--direction host-to-extension|extension-to-host] [--json]
//   node Scripts/valcast-ext/cli.mjs diff-capabilities <old-manifest> <new-manifest> [--json]
//   node Scripts/valcast-ext/cli.mjs scaffold <template> --out <dir> [--id <id>] [--name <name>] [--author <name>] [--force]
//   node Scripts/valcast-ext/cli.mjs list-templates

import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import {
  diffCapabilities,
  validateManifestFile,
  validateWireMessage,
} from "./validate.mjs";
import { scaffoldExtension, TEMPLATES } from "./scaffold.mjs";

const USAGE = `valcast-ext — Native Valcast Extensions CLI (apiVersion: 1)

Commands:
  validate <manifest-or-dir> [--strict] [--check-files] [--json]
      Validate a valcast-extension.json manifest against RFC v1 rules.

  validate-wire <file.json> [--direction auto|host-to-extension|extension-to-host] [--json]
      Validate a single ValcastExtensionWire v1 JSON message or array of messages.

  diff-capabilities <old-manifest> <new-manifest> [--json]
      Detect capability escalations across extension versions (exits 1 if escalated).

  scaffold <template> --out <dir> [--id <reverse-dns-id>] [--name <title>] [--author <name>] [--force]
      Scaffold a starter Native Valcast Extension (${TEMPLATES.join(", ")}).

  list-templates
      List available scaffold templates.
`;

function parseFlags(argv) {
  const positionals = [];
  const flags = {};
  for (let i = 0; i < argv.length; i++) {
    const token = argv[i];
    if (token === "--") {
      positionals.push(...argv.slice(i + 1));
      break;
    }
    if (token.startsWith("--")) {
      const eq = token.indexOf("=");
      if (eq > 0) {
        flags[token.slice(2, eq)] = token.slice(eq + 1);
      } else {
        const key = token.slice(2);
        const next = argv[i + 1];
        if (["strict", "check-files", "json", "force", "help"].includes(key) || next === undefined || next.startsWith("--")) {
          flags[key] = true;
        } else {
          flags[key] = next;
          i++;
        }
      }
    } else if (token === "-h") {
      flags.help = true;
    } else {
      positionals.push(token);
    }
  }
  return { positionals, flags };
}

export function runCli(argv, io = { out: (s) => process.stdout.write(s + "\n"), err: (s) => process.stderr.write(s + "\n") }) {
  const { positionals, flags } = parseFlags(argv);
  const [command, ...rest] = positionals;

  if (!command || flags.help || command === "help") {
    io.out(USAGE.trimEnd());
    return 0;
  }

  switch (command) {
    case "list-templates": {
      if (flags.json) io.out(JSON.stringify({ templates: TEMPLATES }, null, 2));
      else io.out(TEMPLATES.join("\n"));
      return 0;
    }

    case "validate": {
      const target = rest[0];
      if (!target) {
        io.err("Usage: valcast-ext validate <manifest-or-dir> [--strict] [--check-files] [--json]");
        return 2;
      }
      const result = validateManifestFile(target, {
        strict: Boolean(flags.strict),
        checkFiles: Boolean(flags["check-files"]),
      });
      if (flags.json) {
        io.out(
          JSON.stringify(
            {
              ok: result.ok,
              manifestPath: result.manifestPath,
              errors: result.errors,
              warnings: result.warnings,
              capabilitySummary: result.capabilitySummary,
            },
            null,
            2,
          ),
        );
      } else {
        const status = result.ok ? "VALID" : "INVALID";
        io.out(`${status}: ${result.manifestPath}`);
        for (const err of result.errors) io.out(`  ERROR [${err.code}] ${err.path}: ${err.message}`);
        for (const warn of result.warnings) io.out(`  WARN  [${warn.code}] ${warn.path}: ${warn.message}`);
      }
      return result.ok ? 0 : 1;
    }

    case "validate-wire": {
      const target = rest[0];
      if (!target) {
        io.err("Usage: valcast-ext validate-wire <file.json> [--direction auto|host-to-extension|extension-to-host] [--json]");
        return 2;
      }
      const direction = typeof flags.direction === "string" ? flags.direction : "auto";
      let payload;
      try {
        payload = JSON.parse(readFileSync(resolve(target), "utf8"));
      } catch (error) {
        io.err(`Failed to read JSON file '${target}': ${error.message}`);
        return 1;
      }
      const list = Array.isArray(payload) ? payload : [payload];
      const results = list.map((msg, index) => ({ index, ...validateWireMessage(msg, direction) }));
      const ok = results.every((r) => r.ok);
      if (flags.json) {
        io.out(JSON.stringify({ ok, count: results.length, results }, null, 2));
      } else {
        io.out(`${ok ? "VALID" : "INVALID"}: ${results.length} wire message(s)`);
        for (const item of results) {
          for (const err of item.errors) {
            io.out(`  ERROR [${err.code}] [${item.index}].${err.path}: ${err.message}`);
          }
        }
      }
      return ok ? 0 : 1;
    }

    case "diff-capabilities": {
      const [oldPath, newPath] = rest;
      if (!oldPath || !newPath) {
        io.err("Usage: valcast-ext diff-capabilities <old-manifest> <new-manifest> [--json]");
        return 2;
      }
      const prev = validateManifestFile(oldPath);
      const next = validateManifestFile(newPath);
      if (!prev.ok || !next.ok) {
        io.err("Both manifests must be valid before diffing capabilities.");
        return 1;
      }
      const diff = diffCapabilities(prev.manifest, next.manifest);
      if (flags.json) {
        io.out(JSON.stringify(diff, null, 2));
      } else {
        io.out(diff.escalated ? "ESCALATED (re-consent required)" : "NO ESCALATION");
        for (const cap of diff.added) io.out(`  + ${cap}`);
        for (const cap of diff.removed) io.out(`  - ${cap}`);
      }
      return diff.escalated ? 1 : 0;
    }

    case "scaffold": {
      const template = rest[0];
      if (!template || !flags.out || typeof flags.out !== "string") {
        io.err("Usage: valcast-ext scaffold <template> --out <dir> [--id <id>] [--name <name>] [--author <name>] [--force]");
        return 2;
      }
      try {
        const created = scaffoldExtension({
          template,
          outputDir: flags.out,
          id: typeof flags.id === "string" ? flags.id : undefined,
          name: typeof flags.name === "string" ? flags.name : undefined,
          author: typeof flags.author === "string" ? flags.author : undefined,
          force: Boolean(flags.force),
        });
        if (flags.json) {
          io.out(JSON.stringify(created, null, 2));
        } else {
          io.out(`Scaffolded '${created.template}' extension (${created.manifest.id}) in ${created.outputDir}`);
          for (const file of created.files) io.out(`  + ${file}`);
        }
        return 0;
      } catch (error) {
        io.err(`Scaffold failed: ${error.message}`);
        return 1;
      }
    }

    default:
      io.err(`Unknown command '${command}'. Run with --help for usage.`);
      return 2;
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  process.exit(runCli(process.argv.slice(2)));
}
