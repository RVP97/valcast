import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Images: Remove Background

struct ToolboxRemoveBackgroundView: View {
    let coordinator: ToolboxCoordinator
    @State private var resultImage: CGImage?
    @State private var sourceName = "subject"
    @State private var isWorking = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolboxDropZone(
                title: "Drop a photo to lift the subject",
                subtitle: "Runs offline on-device with Apple Vision subject isolation",
                symbol: "person.crop.rectangle.badge.plus",
                allowedTypes: [.image],
                allowsMultiple: false
            ) { urls in
                guard let url = urls.first else { return }
                sourceName = url.deletingPathExtension().lastPathComponent
                isWorking = true
                errorText = nil
                Task {
                    do {
                        resultImage = try await ToolboxNativeServices.removeBackground(from: url)
                    } catch {
                        errorText = error.localizedDescription
                    }
                    isWorking = false
                }
            }

            if isWorking { ProgressView("Lifting subject…") }
            if let errorText { Text(errorText).font(.caption).foregroundStyle(.orange) }

            if let cg = resultImage {
                VStack(alignment: .leading, spacing: 10) {
                    Image(decorative: cg, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 300)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
                    HStack {
                        Button("Copy PNG") { coordinator.copyImageToClipboard(cg) }
                            .buttonStyle(.borderedProminent)
                        Button("Save Transparent PNG…") {
                            guard let url = ToolboxFileDialogs.saveURL(
                                defaultName: "\(sourceName)-nobg.png", contentType: .png)
                            else { return }
                            try? ToolboxNativeServices.writeCGImage(cg, to: url, format: .png)
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Images: Auto-Blur Faces

struct ToolboxBlurFacesView: View {
    let coordinator: ToolboxCoordinator
    @State private var mode: ToolboxNativeServices.FaceBlurMode = .pixelate
    @State private var intensity: Double = 24
    @State private var sourceURL: URL?
    @State private var resultImage: CGImage?
    @State private var faceCount = 0
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Picker(selection: $mode) {
                    ForEach(ToolboxNativeServices.FaceBlurMode.allCases) { m in
                        Text(m.label).tag(m)
                    }
                } label: { EmptyView() }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 240)
                .onChange(of: mode) { reprocess() }

                if mode != .solid {
                    Slider(value: $intensity, in: 10...48) { _ in reprocess() }
                        .frame(width: 140)
                }
            }

            ToolboxDropZone(
                title: "Drop a photo to auto-blur faces",
                subtitle: "Detects every face offline with Vision and redacts pixels permanently",
                symbol: "face.smiling.inverse",
                allowedTypes: [.image],
                allowsMultiple: false
            ) { urls in
                sourceURL = urls.first
                reprocess()
            }

            if isWorking { ProgressView("Detecting faces…") }

            if let cg = resultImage {
                Text("\(faceCount) face(s) redacted")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Image(decorative: cg, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                HStack {
                    Button("Copy Image") { coordinator.copyImageToClipboard(cg) }
                        .buttonStyle(.borderedProminent)
                    Button("Save PNG…") {
                        let stem = sourceURL?.deletingPathExtension().lastPathComponent ?? "redacted"
                        guard let url = ToolboxFileDialogs.saveURL(
                            defaultName: "\(stem)-blurred.png", contentType: .png)
                        else { return }
                        try? ToolboxNativeServices.writeCGImage(cg, to: url, format: .png)
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
            }
        }
    }

    private func reprocess() {
        guard let url = sourceURL else { return }
        isWorking = true
        Task {
            if let res = try? await ToolboxNativeServices.blurFaces(
                in: url, mode: mode, intensity: intensity)
            {
                resultImage = res.image
                faceCount = res.faceCount
            }
            isWorking = false
        }
    }
}

// MARK: - Images: Strip EXIF Metadata

struct ToolboxStripMetadataView: View {
    let coordinator: ToolboxCoordinator
    @State private var statusText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolboxDropZone(
                title: "Drop photos to strip EXIF, GPS, and camera data",
                subtitle: "Saves clean copies beside the originals with “-clean” suffix",
                symbol: "eye.slash",
                allowedTypes: [.image],
                allowsMultiple: true
            ) { urls in
                Task {
                    var cleaned: [URL] = []
                    for url in urls {
                        let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension
                        let stem = url.deletingPathExtension().lastPathComponent
                        let out = url.deletingLastPathComponent().appendingPathComponent("\(stem)-clean.\(ext)")
                        if (try? await ToolboxNativeServices.stripMetadata(from: url, to: out)) != nil {
                            cleaned.append(out)
                        }
                    }
                    statusText = String(localized: "Stripped metadata from \(cleaned.count) image(s)")
                    if !cleaned.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(cleaned) }
                }
            }
            if let statusText {
                Label(statusText, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
    }
}

// MARK: - Images: Batch Convert & Resize

struct ToolboxImageConverterView: View {
    let coordinator: ToolboxCoordinator
    @State private var format: ToolboxNativeServices.ImageOutputFormat = .jpeg
    @State private var quality: Double = 0.85
    @State private var limitSize = false
    @State private var maxDimension = "1920"
    @State private var statusText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Picker("Format", selection: $format) {
                    ForEach(ToolboxNativeServices.ImageOutputFormat.allCases) { f in
                        Text(f.label).tag(f)
                    }
                }
                .frame(width: 160)
                if format == .jpeg || format == .heic {
                    HStack(spacing: 6) {
                        Text("Quality \(Int(quality * 100))%").font(.caption).monospacedDigit()
                        Slider(value: $quality, in: 0.2...1.0).frame(width: 120)
                    }
                }
                Toggle("Max width/height", isOn: $limitSize)
                if limitSize {
                    TextField("px", text: $maxDimension).textFieldStyle(.roundedBorder).frame(width: 72)
                }
            }

            ToolboxDropZone(
                title: "Drop images to convert (HEIC, PNG, JPEG, TIFF, WebP)",
                subtitle: "Converted files are saved in the same folder",
                symbol: "photo.on.rectangle.angled",
                allowedTypes: [.image],
                allowsMultiple: true
            ) { urls in
                let maxPx = limitSize ? Int(maxDimension) : nil
                Task {
                    var outputs: [URL] = []
                    for url in urls {
                        let stem = url.deletingPathExtension().lastPathComponent
                        let out = url.deletingLastPathComponent()
                            .appendingPathComponent("\(stem)-converted.\(format.fileExtension)")
                        if (try? await ToolboxNativeServices.convertImage(
                            from: url, to: out, format: format, quality: quality, maxDimension: maxPx)) != nil
                        {
                            outputs.append(out)
                        }
                    }
                    statusText = String(localized: "Converted \(outputs.count) image(s) to \(format.label)")
                    if !outputs.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(outputs) }
                }
            }
            if let statusText {
                Label(statusText, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
        }
    }
}

// MARK: - PDF: Merge PDFs & Images

struct ToolboxMergePDFView: View {
    let coordinator: ToolboxCoordinator
    @State private var files: [URL] = []
    @State private var statusText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolboxDropZone(
                title: "Drop PDFs or images to combine",
                subtitle: "Add multiple files, then click Merge into One PDF",
                symbol: "doc.on.doc",
                allowedTypes: [.pdf, .image],
                allowsMultiple: true
            ) { urls in
                files.append(contentsOf: urls)
            }

            if !files.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(files.enumerated()), id: \.offset) { idx, url in
                        HStack {
                            Text(verbatim: "\(idx + 1). \(url.lastPathComponent)")
                                .font(.caption)
                                .lineLimit(1)
                            Spacer()
                            Button { files.remove(at: idx) } label: {
                                Image(systemName: "xmark.circle").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
                    }
                    HStack {
                        Button("Merge into One PDF…") {
                            guard let out = ToolboxFileDialogs.saveURL(
                                defaultName: "Merged.pdf", contentType: .pdf)
                            else { return }
                            let list = files
                            Task {
                                if let pages = try? await ToolboxNativeServices.mergePDFsAndImages(urls: list, to: out) {
                                    statusText = String(localized: "Merged \(pages) page(s)")
                                    NSWorkspace.shared.activateFileViewerSelecting([out])
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Clear List") { files.removeAll() }
                    }
                }
            }
            if let statusText { Label(statusText, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
        }
    }
}

// MARK: - PDF: Split & Extract

struct ToolboxSplitPDFView: View {
    let coordinator: ToolboxCoordinator
    @State private var pdfURL: URL?
    @State private var pageCount = 0
    @State private var rangeSpec = "1-3"
    @State private var statusText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolboxDropZone(
                title: "Drop a PDF to split or extract pages",
                subtitle: "Extract custom page ranges like “1-3, 5, 8-10” or split every page",
                symbol: "scissors",
                allowedTypes: [.pdf],
                allowsMultiple: false
            ) { urls in
                guard let url = urls.first else { return }
                pdfURL = url
                pageCount = PDFDocument(url: url)?.pageCount ?? 0
                rangeSpec = pageCount > 1 ? "1-\(min(pageCount, 3))" : "1"
            }

            if let pdfURL {
                Label("\(pdfURL.lastPathComponent) (\(pageCount) pages)", systemImage: "doc.richtext")
                    .font(.callout.weight(.medium))
                HStack(spacing: 10) {
                    TextField("Pages (e.g. 1-3, 5)", text: $rangeSpec)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                    Button("Extract Range…") {
                        let stem = pdfURL.deletingPathExtension().lastPathComponent
                        guard let out = ToolboxFileDialogs.saveURL(
                            defaultName: "\(stem)-extract.pdf", contentType: .pdf)
                        else { return }
                        Task {
                            if let count = try? await ToolboxNativeServices.extractPDFPages(
                                from: pdfURL, rangeSpec: rangeSpec, to: out)
                            {
                                statusText = String(localized: "Extracted \(count) page(s)")
                                NSWorkspace.shared.activateFileViewerSelecting([out])
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Split Every Page…") {
                        guard let folder = ToolboxFileDialogs.chooseOutputFolder(
                            prompt: String(localized: "Split Here"))
                        else { return }
                        Task {
                            if let count = try? await ToolboxNativeServices.splitPDFEveryPage(
                                from: pdfURL, toFolder: folder)
                            {
                                statusText = String(localized: "Split into \(count) PDF files")
                                NSWorkspace.shared.activateFileViewerSelecting([folder])
                            }
                        }
                    }
                }
            }
            if let statusText { Label(statusText, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
        }
    }
}

// MARK: - PDF: Lock, Unlock, PNG Export & OCR

struct ToolboxProtectPDFView: View {
    let coordinator: ToolboxCoordinator
    @State private var pdfURL: URL?
    @State private var password = ""
    @State private var ocrText = ""
    @State private var statusText: String?
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolboxDropZone(
                title: "Drop a PDF to lock, unlock, export images, or OCR",
                subtitle: "Runs locally on-device with PDFKit and Vision",
                symbol: "lock.doc",
                allowedTypes: [.pdf],
                allowsMultiple: false
            ) { urls in
                pdfURL = urls.first
                ocrText = ""
                statusText = nil
            }

            if let pdfURL {
                Label(pdfURL.lastPathComponent, systemImage: "doc.richtext").font(.callout.weight(.medium))
                HStack(spacing: 8) {
                    SecureField("Password", text: $password)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                    Button("Lock PDF…") {
                        guard !password.isEmpty,
                            let out = ToolboxFileDialogs.saveURL(defaultName: "Protected.pdf", contentType: .pdf)
                        else { return }
                        Task {
                            try? await ToolboxNativeServices.protectPDF(from: pdfURL, password: password, to: out)
                            statusText = String(localized: "Saved password-protected PDF")
                            NSWorkspace.shared.activateFileViewerSelecting([out])
                        }
                    }
                    Button("Unlock PDF…") {
                        guard let out = ToolboxFileDialogs.saveURL(defaultName: "Unlocked.pdf", contentType: .pdf)
                        else { return }
                        Task {
                            do {
                                try await ToolboxNativeServices.unlockPDF(from: pdfURL, password: password, to: out)
                                statusText = String(localized: "Saved unlocked PDF")
                                NSWorkspace.shared.activateFileViewerSelecting([out])
                            } catch {
                                statusText = error.localizedDescription
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button("Export Pages to PNG…") {
                        guard let folder = ToolboxFileDialogs.chooseOutputFolder(
                            prompt: String(localized: "Export Here"))
                        else { return }
                        isWorking = true
                        Task {
                            if let count = try? await ToolboxNativeServices.exportPDFPagesToPNG(
                                from: pdfURL, toFolder: folder)
                            {
                                statusText = String(localized: "Exported \(count) PNG page(s)")
                                NSWorkspace.shared.activateFileViewerSelecting([folder])
                            }
                            isWorking = false
                        }
                    }
                    Button("Extract Text (OCR)") {
                        isWorking = true
                        Task {
                            ocrText = (try? await ToolboxNativeServices.ocrPDF(from: pdfURL)) ?? ""
                            isWorking = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            if isWorking { ProgressView("Processing PDF…") }
            if let statusText { Text(statusText).font(.caption).foregroundStyle(.secondary) }
            if !ocrText.isEmpty {
                HStack {
                    Text("Extracted Text").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Copy Text") { coordinator.copyToClipboard(ocrText) }.buttonStyle(.borderless)
                }
                TextEditor(text: .constant(ocrText))
                    .font(.system(size: 12))
                    .frame(height: 180)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            }
        }
    }
}

// MARK: - Mac Utilities: Network Speed Test

struct ToolboxNetworkSpeedView: View {
    let coordinator: ToolboxCoordinator
    @State private var isRunning = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button(isRunning ? "Measuring…" : "Run Speed Test") {
                    isRunning = true
                    errorText = nil
                    Task {
                        do {
                            let res = try await ToolboxNativeServices.runNetworkSpeedTest()
                            coordinator.speedHistory.insert(res, at: 0)
                        } catch {
                            errorText = error.localizedDescription
                        }
                        isRunning = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRunning)

                if isRunning { ProgressView().controlSize(.small) }
            }

            if let errorText { Text(errorText).font(.caption).foregroundStyle(.orange) }

            if let latest = coordinator.speedHistory.first {
                HStack(spacing: 14) {
                    speedCard("Download", String(format: "%.1f Mbps", latest.downloadMbps), symbol: "arrow.down.circle.fill", tint: .blue)
                    speedCard("Upload", String(format: "%.1f Mbps", latest.uploadMbps), symbol: "arrow.up.circle.fill", tint: .green)
                    speedCard("Responsiveness", "\(latest.responsivenessRPM) RPM", symbol: "bolt.circle.fill", tint: .orange)
                }
            }

            if coordinator.speedHistory.count > 1 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recent Runs").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(coordinator.speedHistory.dropFirst().prefix(8)) { run in
                        HStack {
                            Text(run.timestamp.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(verbatim: String(format: "↓ %.1f · ↑ %.1f Mbps · %d RPM", run.downloadMbps, run.uploadMbps, run.responsivenessRPM))
                                .font(.caption.monospacedDigit())
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
                    }
                }
            }
        }
    }

    private func speedCard(_ title: LocalizedStringKey, _ value: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(verbatim: value)
                .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

// MARK: - Mac Utilities: Batch Rename Files

struct ToolboxBatchRenameView: View {
    let coordinator: ToolboxCoordinator
    @State private var files: [URL] = []
    @State private var config = ToolboxDevEngine.BatchRenameConfig()
    @State private var lastApplied: [(from: URL, to: URL)] = []
    @State private var statusText: String?

    var body: some View {
        let plan = ToolboxDevEngine.previewBatchRename(urls: files, config: config)
        VStack(alignment: .leading, spacing: 14) {
            ToolboxDropZone(
                title: "Drop files to batch rename",
                subtitle: "Live before → after preview with instant Undo",
                symbol: "pencil.and.list.clipboard",
                allowedTypes: [.item],
                allowsMultiple: true
            ) { urls in
                files.append(contentsOf: urls.filter { !files.contains($0) })
            }

            HStack(spacing: 8) {
                TextField("Find…", text: $config.findText).textFieldStyle(.roundedBorder)
                TextField("Replace…", text: $config.replaceText).textFieldStyle(.roundedBorder)
                Toggle("Regex", isOn: $config.useRegex)
            }
            HStack(spacing: 8) {
                TextField("Prefix…", text: $config.prefix).textFieldStyle(.roundedBorder)
                TextField("Suffix…", text: $config.suffix).textFieldStyle(.roundedBorder)
                Toggle("Numbering", isOn: $config.addNumbering)
                Picker(selection: $config.caseChange) {
                    ForEach(ToolboxDevEngine.BatchRenameCase.allCases) { c in
                        Text(c.label).tag(c)
                    }
                } label: { EmptyView() }
                .labelsHidden()
                .frame(width: 140)
            }

            if !plan.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(plan.prefix(25)) { item in
                        HStack {
                            Text(verbatim: item.originalName).font(.caption).lineLimit(1)
                            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                            Text(verbatim: item.proposedName)
                                .font(.caption.weight(item.hasChange ? .semibold : .regular))
                                .foregroundStyle(item.hasChange ? Color.accentColor : Color.secondary)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.03)))
                    }
                }

                HStack {
                    Button("Rename \(plan.filter(\.hasChange).count) File(s)") {
                        Task {
                            do {
                                let applied = try await ToolboxNativeServices.applyBatchRename(plan)
                                lastApplied = applied
                                files = applied.map(\.to)
                                statusText = String(localized: "Renamed \(applied.count) file(s)")
                            } catch {
                                statusText = error.localizedDescription
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(plan.filter(\.hasChange).isEmpty)

                    if !lastApplied.isEmpty {
                        Button("Undo Last Rename") {
                            let pairs = lastApplied
                            lastApplied = []
                            Task {
                                await ToolboxNativeServices.undoBatchRename(pairs)
                                files = pairs.map(\.from)
                                statusText = String(localized: "Undid batch rename")
                            }
                        }
                    }
                    Button("Clear") { files.removeAll() }
                }
            }
            if let statusText { Text(statusText).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

// MARK: - Mac Utilities: Fix "App Is Damaged"

struct ToolboxQuarantineView: View {
    let coordinator: ToolboxCoordinator
    @State private var appURL: URL?
    @State private var report: ToolboxNativeServices.QuarantineReport?
    @State private var statusText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolboxDropZone(
                title: "Drop an .app bundle to inspect signature & quarantine",
                subtitle: "Checks code signature before clearing com.apple.quarantine",
                symbol: "checkmark.shield",
                allowedTypes: [.applicationBundle],
                allowsMultiple: false
            ) { urls in
                guard let url = urls.first else { return }
                appURL = url
                statusText = nil
                Task { report = await ToolboxNativeServices.inspectAppQuarantine(at: url) }
            }

            if let report, let appURL {
                GroupBox(report.appName) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: report.signatureSummary).font(.caption).foregroundStyle(.secondary)
                        Label(
                            report.hasQuarantine
                                ? String(localized: "Download quarantine flag is set")
                                : String(localized: "No quarantine flag found"),
                            systemImage: report.hasQuarantine ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                        )
                        .foregroundStyle(report.hasQuarantine ? .orange : .green)

                        if report.hasQuarantine {
                            Button("Clear Quarantine Flag") {
                                Task {
                                    do {
                                        try await ToolboxNativeServices.clearQuarantine(at: appURL)
                                        self.report = await ToolboxNativeServices.inspectAppQuarantine(at: appURL)
                                        statusText = String(localized: "Quarantine cleared — you can open the app now")
                                    } catch {
                                        statusText = error.localizedDescription
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(6)
                }
            }
            if let statusText { Text(statusText).font(.caption).foregroundStyle(.green) }
        }
    }
}

// MARK: - Mac Utilities: Presentation Mode, Eject Disks & Dead Pixel Test

struct ToolboxPresentationView: View {
    let coordinator: ToolboxCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Presentation Mode").font(.headline)
                        Text("Hide desktop icons and keep your Mac awake with one switch.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(coordinator.presentationModeActive ? "Turn Off" : "Turn On") {
                        coordinator.togglePresentationMode()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(8)
            }

            GroupBox {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Eject All External Disks").font(.headline)
                        Text("Safely unmount every removable USB drive and SD card.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Eject All") { coordinator.ejectAllExternalDisks() }
                }
                .padding(8)
            }

            GroupBox {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Dead Pixel Display Test").font(.headline)
                        Text("Cycle solid Red, Green, Blue, White, Black, and Gray across all screens.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Start Test") { coordinator.startDeadPixelTest() }
                }
                .padding(8)
            }
        }
    }
}

// MARK: - Media: Video Compress, Extract Audio & GIF

struct ToolboxVideoToolsView: View {
    let coordinator: ToolboxCoordinator
    @State private var videoURL: URL?
    @State private var preset: ToolboxNativeServices.VideoExportPreset = .medium
    @State private var isWorking = false
    @State private var statusText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolboxDropZone(
                title: "Drop a video (MOV, MP4, M4V)",
                subtitle: "Compress to MP4, extract M4A audio, or export an animated GIF natively",
                symbol: "film",
                allowedTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
                allowsMultiple: false
            ) { urls in
                videoURL = urls.first
                statusText = nil
            }

            if let videoURL {
                Label(videoURL.lastPathComponent, systemImage: "film").font(.callout.weight(.medium))
                HStack(spacing: 10) {
                    Picker(selection: $preset) {
                        ForEach(ToolboxNativeServices.VideoExportPreset.allCases) { p in
                            Text(verbatim: p.rawValue).tag(p)
                        }
                    } label: { EmptyView() }
                    .labelsHidden()
                    .frame(width: 170)

                    Button("Compress MP4…") {
                        let stem = videoURL.deletingPathExtension().lastPathComponent
                        guard let out = ToolboxFileDialogs.saveURL(defaultName: "\(stem)-compressed.mp4", contentType: .mpeg4Movie) else { return }
                        runExport(out) { try await ToolboxNativeServices.compressVideo(input: videoURL, preset: preset, output: out) }
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Extract Audio (M4A)…") {
                        let stem = videoURL.deletingPathExtension().lastPathComponent
                        guard let out = ToolboxFileDialogs.saveURL(defaultName: "\(stem).m4a", contentType: .mpeg4Audio) else { return }
                        runExport(out) { try await ToolboxNativeServices.extractAudioM4A(input: videoURL, output: out) }
                    }

                    Button("Export GIF…") {
                        let stem = videoURL.deletingPathExtension().lastPathComponent
                        guard let out = ToolboxFileDialogs.saveURL(defaultName: "\(stem).gif", contentType: .gif) else { return }
                        runExport(out) { try await ToolboxNativeServices.videoToGIF(input: videoURL, output: out) }
                    }
                }
            }

            if isWorking { ProgressView("Exporting media…") }
            if let statusText { Text(statusText).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func runExport(_ output: URL, _ work: @escaping () async throws -> Void) {
        isWorking = true
        statusText = nil
        Task {
            do {
                try await work()
                statusText = String(localized: "Saved \(output.lastPathComponent)")
                NSWorkspace.shared.activateFileViewerSelecting([output])
            } catch {
                statusText = error.localizedDescription
            }
            isWorking = false
        }
    }
}

// MARK: - Media: On-Device Audio/Video Transcription

struct ToolboxTranscribeView: View {
    let coordinator: ToolboxCoordinator
    @State private var transcript: ToolboxNativeServices.TranscriptResult?
    @State private var showSRT = false
    @State private var isWorking = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ToolboxDropZone(
                title: "Drop an audio or video file to transcribe on-device",
                subtitle: "Uses Apple Speech Recognition offline — export plain text or SRT subtitles",
                symbol: "waveform.and.mic",
                allowedTypes: [.audio, .movie, .mpeg4Movie, .quickTimeMovie, .mp3, .wav],
                allowsMultiple: false
            ) { urls in
                guard let url = urls.first else { return }
                isWorking = true
                errorText = nil
                Task {
                    do {
                        transcript = try await ToolboxNativeServices.transcribeOnDevice(url: url)
                    } catch {
                        errorText = error.localizedDescription
                    }
                    isWorking = false
                }
            }

            if isWorking { ProgressView("Transcribing locally…") }
            if let errorText { Text(errorText).font(.caption).foregroundStyle(.orange) }

            if let transcript {
                let display = showSRT ? transcript.srtText : transcript.plainText
                HStack {
                    Picker(selection: $showSRT) {
                        Text("Plain Text").tag(false)
                        Text("SRT Subtitles").tag(true)
                    } label: { EmptyView() }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                    Spacer()
                    Button("Copy") { coordinator.copyToClipboard(display) }
                        .buttonStyle(.borderedProminent)
                }
                TextEditor(text: .constant(display))
                    .font(.system(size: 12.5, design: showSRT ? .monospaced : .default))
                    .frame(height: 260)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            }
        }
    }
}
