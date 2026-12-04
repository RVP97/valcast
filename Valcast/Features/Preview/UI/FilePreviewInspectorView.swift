import SwiftUI

struct FilePreviewInspectorView: View {
    let document: FilePreviewDocument
    let sha256: String?
    let isComputingSHA256: Bool
    let onComputeSHA256: () -> Void
    let onCopyText: (String, String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                sectionCard(title: String(localized: "File")) {
                    row(String(localized: "Kind"), document.metadata.utTypeDescription)
                    row(String(localized: "UTType"), document.metadata.utTypeIdentifier, monospaced: true)
                    row(String(localized: "Size"), "\(document.metadata.formattedSize) (\(document.metadata.byteCount) B)")
                    if let magic = document.metadata.magicDescription {
                        row(String(localized: "Signature"), magic)
                    }
                    if let perms = document.metadata.posixPermissions {
                        row(String(localized: "Permissions"), perms, monospaced: true)
                    }
                    if let created = document.metadata.createdDate {
                        row(String(localized: "Created"), created.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let modified = document.metadata.modifiedDate {
                        row(String(localized: "Modified"), modified.formatted(date: .abbreviated, time: .shortened))
                    }
                }

                formatSpecificSection

                if !document.metadata.isDirectory {
                    checksumSection
                }
            }
            .padding(Theme.Spacing.xl)
        }
        .background(.bar)
    }

    @ViewBuilder
    private var formatSpecificSection: some View {
        switch document.payload {
        case .image(let img, _, _):
            sectionCard(title: String(localized: "Image & EXIF")) {
                if let w = img.pixelWidth, let h = img.pixelHeight {
                    row(String(localized: "Dimensions"), "\(w) × \(h) px")
                }
                if let dpiW = img.dpiWidth, let dpiH = img.dpiHeight {
                    row(String(localized: "Resolution"), "\(Int(dpiW.rounded())) × \(Int(dpiH.rounded())) DPI")
                }
                if let model = img.colorModel {
                    row(String(localized: "Color Model"), model)
                }
                if let profile = img.colorProfileName {
                    row(String(localized: "Color Profile"), profile)
                }
                if let depth = img.bitDepth {
                    row(String(localized: "Bit Depth"), "\(depth)-bit")
                }
                if let make = img.cameraMake ?? img.cameraModel {
                    let camera = [img.cameraMake, img.cameraModel]
                        .compactMap { $0 }
                        .joined(separator: " ")
                    row(String(localized: "Camera"), camera.isEmpty ? make : camera)
                }
                if let lens = img.lensModel {
                    row(String(localized: "Lens"), lens)
                }
                if let focal = img.focalLength {
                    row(String(localized: "Focal Length"), focal)
                }
                if let fNum = img.fNumber {
                    row(String(localized: "Aperture"), fNum)
                }
                if let exp = img.exposureTime {
                    row(String(localized: "Shutter"), exp)
                }
                if let iso = img.iso {
                    row(String(localized: "ISO"), "\(iso)")
                }
                if let taken = img.dateTaken {
                    row(String(localized: "Captured"), taken)
                }
            }

        case .media(let media, _):
            sectionCard(title: String(localized: "Media")) {
                if let w = media.videoWidth, let h = media.videoHeight {
                    row(String(localized: "Resolution"), "\(w) × \(h)")
                }
                if let fps = media.frameRate {
                    row(String(localized: "Frame Rate"), String(format: "%.2f fps", fps))
                }
                if let vCodec = media.videoCodec {
                    row(String(localized: "Video Codec"), vCodec)
                }
                if let aCodec = media.audioCodec {
                    row(String(localized: "Audio Codec"), aCodec)
                }
                if let kbps = media.bitrateKbps {
                    row(String(localized: "Bitrate"), "\(kbps) kbps")
                }
                if let hz = media.sampleRateHz {
                    row(String(localized: "Sample Rate"), "\(hz) Hz")
                }
                if let ch = media.channelCount {
                    row(String(localized: "Channels"), "\(ch)")
                }
            }

        case .font(let font):
            sectionCard(title: String(localized: "Font")) {
                row(String(localized: "Family"), font.familyName)
                row(String(localized: "Style"), font.styleName)
                row(String(localized: "PostScript"), font.postScriptName, monospaced: true)
                row(String(localized: "Glyphs"), "\(font.glyphCount)")
                if let version = font.version {
                    row(String(localized: "Version"), version)
                }
            }

        case .archive(let archive):
            sectionCard(title: String(localized: "Archive")) {
                row(String(localized: "Files"), "\(archive.fileCount)")
                row(String(localized: "Folders"), "\(archive.directoryCount)")
                row(String(localized: "Uncompressed"), HexDumpModel.formatByteCount(archive.totalUncompressedBytes))
                if let compressed = archive.totalCompressedBytes {
                    row(String(localized: "Compressed"), HexDumpModel.formatByteCount(compressed))
                }
                if let saved = archive.compressionRatioPercent {
                    row(String(localized: "Savings"), "\(saved)%")
                }
            }

        case .sqlite(let db):
            sectionCard(title: String(localized: "SQLite")) {
                row(String(localized: "Tables"), "\(db.tables.count)")
                row(String(localized: "Total Rows"), "\(db.totalRows)")
            }

        default:
            EmptyView()
        }
    }

    private var checksumSection: some View {
        sectionCard(title: String(localized: "SHA-256")) {
            if let sha256 {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(verbatim: sha256)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Button("Copy SHA-256") {
                        onCopyText(sha256, String(localized: "Copied SHA-256"))
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            } else if isComputingSHA256 {
                HStack(spacing: Theme.Spacing.sm) {
                    ProgressView().controlSize(.small)
                    Text("Calculating…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Button("Calculate SHA-256") {
                    onComputeSHA256()
                }
                .font(.caption)
            }
        }
    }

    private func sectionCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(verbatim: title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                content()
            }
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .fill(Theme.Colors.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
            )
        }
    }

    private func row(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: label)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text(verbatim: value)
                .font(monospaced ? .system(size: 11.5, design: .monospaced) : .caption)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
    }
}
