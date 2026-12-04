import SwiftUI

struct HexPreviewView: View {
    let slice: HexDumpSlice
    let isLoading: Bool
    let magicDescription: String?
    let fontSize: FilePreviewCodeFontSize
    let onSelectPage: (Int) -> Void
    let onCopyText: (String, String) -> Void

    @State private var jumpText = ""

    var body: some View {
        VStack(spacing: 0) {
            columnHeader
            Divider()

            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if slice.rows.isEmpty {
                ContentUnavailableView(
                    String(localized: "Empty File"),
                    systemImage: "memorychip",
                    description: Text("This file contains 0 bytes.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView([.horizontal, .vertical]) {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(slice.rows) { row in
                            HStack(spacing: Theme.Spacing.xl) {
                                Text(verbatim: row.offsetLabel)
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 78, alignment: .leading)

                                Text(verbatim: "\(row.hexLeft)  \(row.hexRight)")
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)

                                Text(verbatim: row.ascii)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            .font(.system(size: fontSize.pointSize, design: .monospaced))
                            .padding(.horizontal, Theme.Spacing.xl)
                            .padding(.vertical, 1)
                            .contextMenu {
                                Button("Copy Hex Row") {
                                    onCopyText(
                                        "\(row.hexLeft) \(row.hexRight)".trimmingCharacters(in: .whitespaces),
                                        String(localized: "Copied hex bytes"))
                                }
                                Button("Copy Offset") {
                                    onCopyText("0x\(row.offsetLabel)", String(localized: "Copied offset"))
                                }
                            }
                        }
                    }
                    .padding(.vertical, Theme.Spacing.sm)
                }
            }

            Divider()
            pagingFooter
        }
    }

    private var columnHeader: some View {
        HStack(spacing: Theme.Spacing.xl) {
            Text(verbatim: "OFFSET")
                .frame(width: 78, alignment: .leading)
            Text(verbatim: "00 01 02 03 04 05 06 07  08 09 0A 0B 0C 0D 0E 0F")
            Text(verbatim: "ASCII")
            Spacer()
            if let magic = magicDescription {
                Text(verbatim: magic)
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
            }
        }
        .font(.system(size: max(10, fontSize.pointSize - 1), weight: .semibold, design: .monospaced))
        .foregroundStyle(.secondary)
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }

    private var pagingFooter: some View {
        HStack(spacing: Theme.Spacing.md) {
            Text(
                verbatim: "0x\(HexDumpModel.formatOffset(slice.startOffset)) – 0x\(HexDumpModel.formatOffset(slice.endOffset))"
            )
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)

            Spacer()

            if slice.totalPages > 1 {
                HStack(spacing: Theme.Spacing.sm) {
                    Button {
                        onSelectPage(max(0, slice.pageIndex - 1))
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.borderless)
                    .disabled(slice.pageIndex <= 0)

                    Text("Page \(slice.pageIndex + 1) of \(slice.totalPages)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Button {
                        onSelectPage(min(slice.totalPages - 1, slice.pageIndex + 1))
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.borderless)
                    .disabled(slice.pageIndex + 1 >= slice.totalPages)

                    TextField(String(localized: "Page"), text: $jumpText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 62)
                        .onSubmit {
                            if let page = Int(jumpText.trimmingCharacters(in: .whitespaces)),
                               page >= 1, page <= slice.totalPages
                            {
                                onSelectPage(page - 1)
                            }
                            jumpText = ""
                        }
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }
}
