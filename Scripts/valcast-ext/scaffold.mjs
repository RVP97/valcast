// Scaffolder for Native Valcast Extensions (`swift-process`, `js-worker`, and reference manifests
// for `banxico`, `fiscalisto`, and `mailroom`).

import { existsSync, mkdirSync, readdirSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { REFERENCE_MANIFESTS } from "./samples.mjs";
import { validateManifest } from "./validate.mjs";

export const TEMPLATES = ["swift-process", "js-worker", "banxico", "fiscalisto", "mailroom"];

function slugify(value) {
  return String(value)
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "") || "extension";
}

function binaryNameFromId(id) {
  const leaf = String(id).split(".").pop() || "extension";
  return `${slugify(leaf)}-ext`;
}

const DEFAULT_ICON_SVG = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" fill="none">
  <rect width="64" height="64" rx="16" fill="#18181B"/>
  <path d="M20 22L32 44L44 22" stroke="#F4F4F5" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>
</svg>
`;

function swiftPackageTemplate(executableName) {
  return `// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "${executableName}",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "${executableName}", targets: ["${executableName}"]),
    ],
    targets: [
        .executableTarget(
            name: "${executableName}",
            path: "Sources"
        ),
    ]
)
`;
}

function swiftStringLiteral(value) {
  return String(value)
    .replace(/\\/g, "\\\\")
    .replace(/"/g, '\\"')
    .replace(/\n/g, "\\n")
    .replace(/\r/g, "\\r")
    .replace(/\t/g, "\\t");
}

function swiftMainTemplate(manifest) {
  const firstCommand = manifest.commands[0];
  return `import Foundation

// Minimal ValcastExtensionWire v1 loop (4-byte big-endian length prefix + UTF-8 JSON).
// Build universal binary: swift build -c release && cp .build/release/${binaryNameFromId(manifest.id)} ${manifest.runtime.entrypoint}

private func writeFrame(_ object: [String: Any]) throws {
    let payload = try JSONSerialization.data(withJSONObject: object)
    var length = UInt32(payload.count).bigEndian
    let header = Data(bytes: &length, count: 4)
    FileHandle.standardOutput.write(header)
    FileHandle.standardOutput.write(payload)
}

private func readFrame() -> [String: Any]? {
    let header = FileHandle.standardInput.readData(ofLength: 4)
    guard header.count == 4 else { return nil }
    let length = header.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
    guard length > 0, length <= 4 * 1024 * 1024 else { return nil }
    let payload = FileHandle.standardInput.readData(ofLength: Int(length))
    guard payload.count == Int(length) else { return nil }
    return (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any]
}

try writeFrame([
    "type": "ready",
    "apiVersion": 1,
    "extensionVersion": "${swiftStringLiteral(manifest.version)}",
])

while let message = readFrame() {
    guard let type = message["type"] as? String else { continue }
    switch type {
    case "launch":
        let sessionId = message["sessionId"] as? String ?? "s1"
        let root: [String: Any] = [
            "id": 1,
            "type": "List",
            "props": ["searchBarPlaceholder": "Search ${swiftStringLiteral(manifest.name)}…"],
            "children": [
                [
                    "id": 2,
                    "type": "List.Item",
                    "props": [
                        "id": "welcome",
                        "title": "${swiftStringLiteral(firstCommand.title)}",
                        "subtitle": "${swiftStringLiteral(manifest.id)}",
                    ],
                    "children": [],
                ],
            ],
        ]
        try writeFrame([
            "type": "render",
            "sessionId": sessionId,
            "revision": 1,
            "root": root,
        ])
    case "shutdown":
        exit(0)
    default:
        break
    }
}
`;
}

function jsWorkerTemplate(manifest) {
  const firstCommand = manifest.commands[0];
  return `// Minimal ValcastExtensionWire v1 worker (${manifest.id}).
// Communicates via 4-byte big-endian length-prefixed UTF-8 JSON frames over stdio.

function writeFrame(message) {
  const body = Buffer.from(JSON.stringify(message), "utf8");
  const header = Buffer.alloc(4);
  header.writeUInt32BE(body.length, 0);
  process.stdout.write(Buffer.concat([header, body]));
}

writeFrame({ type: "ready", apiVersion: 1, extensionVersion: ${JSON.stringify(manifest.version)} });

let pending = Buffer.alloc(0);
process.stdin.on("data", (chunk) => {
  pending = Buffer.concat([pending, chunk]);
  while (pending.length >= 4) {
    const length = pending.readUInt32BE(0);
    if (pending.length < 4 + length) break;
    const message = JSON.parse(pending.subarray(4, 4 + length).toString("utf8"));
    pending = pending.subarray(4 + length);
    handleMessage(message);
  }
});

function handleMessage(message) {
  if (message.type === "launch") {
    writeFrame({
      type: "render",
      sessionId: message.sessionId,
      revision: 1,
      root: {
        id: 1,
        type: "List",
        props: { searchBarPlaceholder: ${JSON.stringify(`Search ${manifest.name}…`)} },
        children: [
          {
            id: 2,
            type: "List.Item",
            props: {
              id: "welcome",
              title: ${JSON.stringify(firstCommand.title)},
              subtitle: ${JSON.stringify(manifest.id)},
            },
            children: [],
          },
        ],
      },
    });
  } else if (message.type === "shutdown") {
    process.exit(0);
  }
}
`;
}

function readmeTemplate(manifest) {
  return `# ${manifest.name} (\`${manifest.id}\`)

Native Valcast Extension (\`apiVersion: 1\`, runtime: \`${manifest.runtime.kind}\`).

## Validate

\`\`\`bash
node Scripts/valcast-ext/cli.mjs validate valcast-extension.json
\`\`\`

## Commands

${manifest.commands.map((cmd) => `- \`${cmd.name}\` (\`${cmd.mode}\`): ${cmd.title}`).join("\n")}
`;
}

function buildStarterManifest({ template, id, name, author, description }) {
  if (REFERENCE_MANIFESTS[template]) {
    const base = structuredClone(REFERENCE_MANIFESTS[template]);
    if (id) base.id = id;
    if (name) base.name = name;
    if (author) base.author = { ...base.author, name: author };
    if (description) base.description = description;
    return base;
  }

  const resolvedId = id ?? (template === "js-worker" ? "com.example.hello-worker" : "com.example.hello-native");
  const resolvedName = name ?? (template === "js-worker" ? "Hello Worker" : "Hello Native");
  const exeName = binaryNameFromId(resolvedId);

  const runtime =
    template === "js-worker"
      ? {
          kind: "js-worker",
          entrypoint: "dist/index.mjs",
          idleTimeoutSeconds: 15,
        }
      : {
          kind: "swift-process",
          entrypoint: `bin/${exeName}`,
          architectures: ["arm64", "x86_64"],
          idleTimeoutSeconds: 15,
        };

  return {
    $schema: "https://valcast.vallepinto.com/schemas/extension-v1.json",
    apiVersion: 1,
    id: resolvedId,
    name: resolvedName,
    version: "0.1.0",
    minValcastVersion: "0.19.0",
    description: description ?? `Native Valcast Extension (${template}).`,
    author: {
      name: author ?? "Valcast Author",
    },
    license: "MIT",
    icon: {
      symbol: "sparkles",
      tint: "blue",
      asset: "assets/icon.svg",
    },
    runtime,
    capabilities: {
      network: "none",
      keychain: "none",
      clipboard: "none",
      filesystem: "none",
      shell: "none",
      notifications: false,
      valcast: {},
    },
    preferences: [],
    commands: [
      {
        name: "index",
        title: resolvedName,
        mode: "view",
        keywords: [slugify(resolvedName)],
      },
    ],
  };
}

/**
 * Scaffolds a Native Valcast Extension into `outputDir`.
 */
export function scaffoldExtension({
  template = "swift-process",
  outputDir,
  id,
  name,
  author,
  description,
  force = false,
}) {
  if (!TEMPLATES.includes(template)) {
    throw new Error(`Unknown template '${template}'. Available templates: ${TEMPLATES.join(", ")}.`);
  }
  if (!outputDir) {
    throw new Error("Missing required outputDir.");
  }

  const targetDir = resolve(outputDir);
  if (existsSync(targetDir) && readdirSync(targetDir).length > 0 && !force) {
    throw new Error(`Target directory '${targetDir}' is not empty. Pass --force to overwrite.`);
  }

  const manifest = buildStarterManifest({ template, id, name, author, description });
  const validation = validateManifest(manifest);
  if (!validation.ok) {
    const details = validation.errors.map((e) => `${e.path}: ${e.message}`).join("; ");
    throw new Error(`Generated manifest failed validation: ${details}`);
  }

  const files = new Map();
  files.set("valcast-extension.json", JSON.stringify(manifest, null, 2) + "\n");
  files.set("assets/icon.svg", DEFAULT_ICON_SVG);
  files.set("README.md", readmeTemplate(manifest));

  if (manifest.runtime.kind === "swift-process") {
    const exeName = binaryNameFromId(manifest.id);
    files.set("Package.swift", swiftPackageTemplate(exeName));
    files.set("Sources/main.swift", swiftMainTemplate(manifest));
  } else {
    files.set(manifest.runtime.entrypoint, jsWorkerTemplate(manifest));
  }

  for (const [relPath, content] of files) {
    const fullPath = join(targetDir, relPath);
    mkdirSync(dirname(fullPath), { recursive: true });
    writeFileSync(fullPath, content, "utf8");
  }

  return {
    outputDir: targetDir,
    template,
    manifest,
    files: [...files.keys()],
  };
}
