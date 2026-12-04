import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ToolboxToolDetailRouter: View {
    let tool: ToolboxTool
    let coordinator: ToolboxCoordinator

    var body: some View {
        switch tool {
        case .jsonFormatter: ToolboxJSONView(coordinator: coordinator)
        case .jwtDecoder: ToolboxJWTView(coordinator: coordinator)
        case .base64URL: ToolboxBase64URLView(coordinator: coordinator)
        case .hashGenerator: ToolboxHashView(coordinator: coordinator)
        case .uuidPassword: ToolboxUUIDPasswordView(coordinator: coordinator)
        case .timestampConverter: ToolboxTimestampView(coordinator: coordinator)
        case .regexTester: ToolboxRegexView(coordinator: coordinator)
        case .textTransform: ToolboxTextTransformView(coordinator: coordinator)
        case .qrCode: ToolboxQRCodeView(coordinator: coordinator)
        case .removeBackground: ToolboxRemoveBackgroundView(coordinator: coordinator)
        case .blurFaces: ToolboxBlurFacesView(coordinator: coordinator)
        case .stripMetadata: ToolboxStripMetadataView(coordinator: coordinator)
        case .imageConverter: ToolboxImageConverterView(coordinator: coordinator)
        case .mergePDF: ToolboxMergePDFView(coordinator: coordinator)
        case .splitPDF: ToolboxSplitPDFView(coordinator: coordinator)
        case .protectPDF: ToolboxProtectPDFView(coordinator: coordinator)
        case .networkSpeedTest: ToolboxNetworkSpeedView(coordinator: coordinator)
        case .batchRename: ToolboxBatchRenameView(coordinator: coordinator)
        case .fixQuarantine: ToolboxQuarantineView(coordinator: coordinator)
        case .presentationMode: ToolboxPresentationView(coordinator: coordinator)
        case .videoTools: ToolboxVideoToolsView(coordinator: coordinator)
        case .transcribeAudio: ToolboxTranscribeView(coordinator: coordinator)
        }
    }
}

// MARK: - Shared File Drop & Picker Helpers

struct ToolboxDropZone: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let symbol: String
    let allowedTypes: [UTType]
    let allowsMultiple: Bool
    let onPicked: ([URL]) -> Void

    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)
            Text(title)
                .font(.subheadline.weight(.medium))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Choose Files…") { chooseFiles() }
                .controlSize(.small)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.primary.opacity(0.14),
                    style: StrokeStyle(lineWidth: 1.25, dash: [6, 4]))
        )
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            handleDrop(providers)
        }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = allowsMultiple
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = allowedTypes
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            onPicked(panel.urls)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var matched = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            matched = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let u = item as? URL {
                    url = u
                } else {
                    url = nil
                }
                if let url {
                    Task { @MainActor in onPicked([url]) }
                }
            }
        }
        return matched
    }
}

@MainActor
enum ToolboxFileDialogs {
    static func saveURL(defaultName: String, contentType: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName
        panel.allowedContentTypes = [contentType]
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseOutputFolder(prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = prompt
        return panel.runModal() == .OK ? panel.url : nil
    }
}

// MARK: - 1. JSON & CSV Formatter

private struct ToolboxJSONView: View {
    let coordinator: ToolboxCoordinator
    @State private var input = ""
    @State private var output = ""
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button("Format JSON") { run { try ToolboxDevEngine.formatJSON(input, pretty: true) } }
                    .buttonStyle(.borderedProminent)
                Button("Minify JSON") { run { try ToolboxDevEngine.formatJSON(input, pretty: false) } }
                Button("CSV → JSON") { run { try ToolboxDevEngine.csvToJSON(input) } }
                Spacer()
                if !output.isEmpty {
                    Button("Copy Output") { coordinator.copyToClipboard(output) }
                }
            }

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Input").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    TextEditor(text: $input)
                        .font(.system(size: 12.5, design: .monospaced))
                        .frame(height: 380)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Output").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    TextEditor(text: .constant(output))
                        .font(.system(size: 12.5, design: .monospaced))
                        .frame(height: 380)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func run(_ op: () throws -> String) {
        do {
            output = try op()
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - 2. JWT Decoder

private struct ToolboxJWTView: View {
    let coordinator: ToolboxCoordinator
    @State private var token = ""

    var body: some View {
        let decoded = try? ToolboxDevEngine.decodeJWT(token)
        VStack(alignment: .leading, spacing: 12) {
            TextEditor(text: $token)
                .font(.system(size: 12.5, design: .monospaced))
                .frame(height: 92)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))

            if let decoded {
                if let exp = decoded.expiresAt {
                    let expired = exp < .now
                    Label(
                        expired
                            ? String(localized: "Expired on \(exp.formatted(date: .abbreviated, time: .shortened))")
                            : String(localized: "Valid until \(exp.formatted(date: .abbreviated, time: .shortened))"),
                        systemImage: expired ? "xmark.seal.fill" : "checkmark.seal.fill"
                    )
                    .font(.callout.weight(.medium))
                    .foregroundStyle(expired ? .red : .green)
                }

                codeBox(title: "Header", text: decoded.headerJSON)
                codeBox(title: "Payload", text: decoded.payloadJSON)
            } else if !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Label("Paste a valid JWT (header.payload.signature)", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func codeBox(title: LocalizedStringKey, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button("Copy") { coordinator.copyToClipboard(text) }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            Text(verbatim: text)
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        }
    }
}

// MARK: - 3. Base64 & URL

private struct ToolboxBase64URLView: View {
    let coordinator: ToolboxCoordinator
    @State private var input = ""
    @State private var output = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button("Base64 Encode") { output = ToolboxDevEngine.encodeBase64(input) }
                    .buttonStyle(.borderedProminent)
                Button("Base64 Decode") {
                    output = ToolboxDevEngine.decodeBase64(input) ?? String(localized: "Invalid Base64")
                }
                Button("URL Encode") { output = ToolboxDevEngine.encodeURL(input) }
                Button("URL Decode") { output = ToolboxDevEngine.decodeURL(input) }
                Spacer()
                if !output.isEmpty {
                    Button("Copy Output") { coordinator.copyToClipboard(output) }
                }
            }
            TextEditor(text: $input)
                .font(.system(size: 12.5, design: .monospaced))
                .frame(height: 150)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            TextEditor(text: .constant(output))
                .font(.system(size: 12.5, design: .monospaced))
                .frame(height: 150)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        }
    }
}

// MARK: - 4. Hash Generator

private struct ToolboxHashView: View {
    let coordinator: ToolboxCoordinator
    @State private var input = ""
    @State private var fileHashes: ToolboxDevEngine.HashDigestSet?
    @State private var fileName: String?

    var body: some View {
        let digests = fileHashes ?? ToolboxDevEngine.hashes(for: Data(input.utf8))
        VStack(alignment: .leading, spacing: 14) {
            ToolboxDropZone(
                title: "Drop a file to hash, or type text below",
                subtitle: "Computes MD5, SHA-1, SHA-256, and SHA-512 locally",
                symbol: "number.square",
                allowedTypes: [.item],
                allowsMultiple: false
            ) { urls in
                guard let url = urls.first, let data = try? Data(contentsOf: url) else { return }
                fileName = url.lastPathComponent
                fileHashes = ToolboxDevEngine.hashes(for: data)
            }

            if let fileName {
                HStack {
                    Label(fileName, systemImage: "doc")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Button("Switch to Text") {
                        self.fileName = nil
                        self.fileHashes = nil
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            } else {
                TextEditor(text: $input)
                    .font(.system(size: 12.5, design: .monospaced))
                    .frame(height: 90)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            }

            digestRow("SHA-256", digests.sha256)
            digestRow("SHA-512", digests.sha512)
            digestRow("SHA-1", digests.sha1)
            digestRow("MD5", digests.md5)
        }
    }

    private func digestRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(verbatim: label)
                .font(.caption.weight(.semibold))
                .frame(width: 64, alignment: .leading)
                .foregroundStyle(.secondary)
            Text(verbatim: value)
                .font(.system(size: 11.5, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer()
            Button("Copy") { coordinator.copyToClipboard(value) }
                .buttonStyle(.borderless)
                .font(.caption)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
    }
}

// MARK: - 5. UUID & Secure Password Generator

private struct ToolboxUUIDPasswordView: View {
    let coordinator: ToolboxCoordinator
    @State private var length: Double = 20
    @State private var uppercase = true
    @State private var lowercase = true
    @State private var digits = true
    @State private var symbols = true
    @State private var password = ToolboxDevEngine.generatePassword(
        length: 20, uppercase: true, lowercase: true, digits: true, symbols: true)
    @State private var uuids: [String] = (0..<5).map { _ in UUID().uuidString }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            GroupBox("Password Generator") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(verbatim: password)
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer()
                        Button("Regenerate") { regenPassword() }
                        Button("Copy") { coordinator.copyToClipboard(password) }
                            .buttonStyle(.borderedProminent)
                    }
                    HStack(spacing: 14) {
                        HStack(spacing: 6) {
                            Text("Length: \(Int(length))").font(.caption).monospacedDigit()
                            Slider(value: $length, in: 8...64, step: 1) { _ in regenPassword() }
                                .frame(width: 140)
                        }
                        Toggle("A-Z", isOn: $uppercase).onChange(of: uppercase) { regenPassword() }
                        Toggle("a-z", isOn: $lowercase).onChange(of: lowercase) { regenPassword() }
                        Toggle("0-9", isOn: $digits).onChange(of: digits) { regenPassword() }
                        Toggle("!@#", isOn: $symbols).onChange(of: symbols) { regenPassword() }
                    }
                }
                .padding(8)
            }

            GroupBox("UUID v4") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Button("Generate 5 UUIDs") { uuids = (0..<5).map { _ in UUID().uuidString } }
                        Button("Copy All") { coordinator.copyToClipboard(uuids.joined(separator: "\n")) }
                        Spacer()
                    }
                    ForEach(uuids, id: \.self) { id in
                        HStack {
                            Text(verbatim: id)
                                .font(.system(size: 12.5, design: .monospaced))
                                .textSelection(.enabled)
                            Spacer()
                            Button("Copy") { coordinator.copyToClipboard(id) }
                                .buttonStyle(.borderless)
                                .font(.caption)
                        }
                    }
                }
                .padding(8)
            }
        }
    }

    private func regenPassword() {
        password = ToolboxDevEngine.generatePassword(
            length: Int(length), uppercase: uppercase, lowercase: lowercase,
            digits: digits, symbols: symbols)
    }
}

// MARK: - 6. Unix Timestamp Converter

private struct ToolboxTimestampView: View {
    let coordinator: ToolboxCoordinator
    @State private var input = "\(Int(Date.now.timeIntervalSince1970))"

    var body: some View {
        let parsed = ToolboxDevEngine.parseTimestamp(input)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                TextField("Unix seconds, milliseconds, or ISO-8601…", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                Button("Now") { input = "\(Int(Date.now.timeIntervalSince1970))" }
            }

            if let date = parsed {
                let sec = "\(Int(date.timeIntervalSince1970))"
                let ms = "\(Int(date.timeIntervalSince1970 * 1000))"
                let iso = ISO8601DateFormatter().string(from: date)
                let local = date.formatted(date: .complete, time: .complete)
                tsRow("Seconds", sec)
                tsRow("Milliseconds", ms)
                tsRow("ISO-8601", iso)
                tsRow("Local", local)
            }
        }
    }

    private func tsRow(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 96, alignment: .leading)
            Text(verbatim: value).font(.system(size: 12.5, design: .monospaced)).textSelection(.enabled)
            Spacer()
            Button("Copy") { coordinator.copyToClipboard(value) }.buttonStyle(.borderless).font(.caption)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
    }
}

// MARK: - 7. Regex Tester

private struct ToolboxRegexView: View {
    let coordinator: ToolboxCoordinator
    @State private var pattern = "\\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}\\b"
    @State private var sample = "Contact alice@example.com or bob+dev@valcast.app for details."
    @State private var caseInsensitive = true

    var body: some View {
        let result = Result {
            try ToolboxDevEngine.evaluateRegex(pattern: pattern, in: sample, caseInsensitive: caseInsensitive)
        }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Regular expression pattern…", text: $pattern)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                Toggle("Ignore case", isOn: $caseInsensitive)
            }
            TextEditor(text: $sample)
                .font(.system(size: 12.5, design: .monospaced))
                .frame(height: 120)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))

            switch result {
            case .success(let matches):
                Text("\(matches.count) match(es)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(matches) { match in
                    HStack {
                        Text(verbatim: match.fullMatch)
                            .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.accentColor)
                        if !match.groups.isEmpty {
                            Text(verbatim: "Groups: \(match.groups.joined(separator: ", "))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Copy") { coordinator.copyToClipboard(match.fullMatch) }
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
                }
            case .failure(let error):
                Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}

// MARK: - 8. Case Converter, Word Counter & URL Tracking Stripper

private struct ToolboxTextTransformView: View {
    let coordinator: ToolboxCoordinator
    @State private var text = ""

    var body: some View {
        let stats = ToolboxDevEngine.textStats(text)
        VStack(alignment: .leading, spacing: 12) {
            TextEditor(text: $text)
                .font(.system(size: 13))
                .frame(height: 150)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))

            HStack(spacing: 14) {
                Text("\(stats.words) words").font(.caption).monospacedDigit()
                Text("\(stats.characters) chars").font(.caption).monospacedDigit()
                Text("\(stats.lines) lines").font(.caption).monospacedDigit()
                Text("\(stats.bytes) bytes").font(.caption).monospacedDigit()
                Spacer()
                Button("Strip URL Tracking") {
                    text = ToolboxDevEngine.stripTrackingParams(from: text)
                    coordinator.copyToClipboard(text, label: String(localized: "Cleaned URL copied"))
                }
                .buttonStyle(.borderedProminent)
            }
            .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                ForEach(ToolboxDevEngine.TextCaseStyle.allCases) { style in
                    Button(style.label) {
                        text = ToolboxDevEngine.convertCase(text, to: style)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

// MARK: - 9. QR Code & Wi-Fi QR Generator

private struct ToolboxQRCodeView: View {
    let coordinator: ToolboxCoordinator
    @State private var mode = 0
    @State private var payload = "https://valcast.vallepinto.com"
    @State private var ssid = ""
    @State private var wifiPassword = ""

    private var activePayload: String {
        mode == 0 ? payload : ToolboxDevEngine.wifiQRPayload(ssid: ssid, password: wifiPassword)
    }

    var body: some View {
        let qr = ToolboxNativeServices.generateQRCode(payload: activePayload, size: 512)
        VStack(alignment: .leading, spacing: 14) {
            Picker(selection: $mode) {
                Text("Text / URL").tag(0)
                Text("Wi-Fi Network").tag(1)
            } label: { EmptyView() }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 240)

            if mode == 0 {
                TextField("URL or text…", text: $payload)
                    .textFieldStyle(.roundedBorder)
            } else {
                HStack {
                    TextField("Wi-Fi Name (SSID)", text: $ssid).textFieldStyle(.roundedBorder)
                    SecureField("Password", text: $wifiPassword).textFieldStyle(.roundedBorder)
                }
            }

            if let qr {
                HStack(spacing: 20) {
                    Image(decorative: qr, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 200, height: 200)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                    VStack(alignment: .leading, spacing: 10) {
                        Button("Copy QR Image") { coordinator.copyImageToClipboard(qr) }
                            .buttonStyle(.borderedProminent)
                        Button("Save PNG…") {
                            guard let url = ToolboxFileDialogs.saveURL(defaultName: "qr-code.png", contentType: .png) else { return }
                            try? ToolboxNativeServices.writeCGImage(qr, to: url, format: .png)
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                    }
                }
            }
        }
    }
}
