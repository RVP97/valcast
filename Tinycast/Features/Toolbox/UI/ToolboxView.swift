import AppKit
import SwiftUI

/// Native sidebar + single-tool studio layout modeled after Apple-native offline macOS toolboxes.
struct ToolboxView: View {
    @Bindable var coordinator: ToolboxCoordinator
    @State private var searchQuery = ""

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detailCanvas
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 780, minHeight: 520)
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("Search tools…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary))
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 6)

            List(selection: $coordinator.selectedTool) {
                ForEach(filteredCategories, id: \.category) { section in
                    Section {
                        ForEach(section.tools) { tool in
                            Label(tool.title, systemImage: tool.symbol)
                                .font(.system(size: 12.5))
                                .tag(tool)
                        }
                    } header: {
                        Label(section.category.title, systemImage: section.category.symbol)
                            .font(.caption.weight(.semibold))
                    }
                }
            }
            .listStyle(.sidebar)
        }
        .navigationSplitViewColumnWidth(min: 210, ideal: 232, max: 270)
    }

    private var filteredCategories: [(category: ToolboxCategory, tools: [ToolboxTool])] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ToolboxCategory.allCases.compactMap { category in
            let tools = ToolboxTool.tools(in: category).filter { tool in
                q.isEmpty
                    || tool.title.lowercased().contains(q)
                    || tool.subtitle.lowercased().contains(q)
                    || category.title.lowercased().contains(q)
            }
            return tools.isEmpty ? nil : (category, tools)
        }
    }

    private var detailCanvas: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: coordinator.selectedTool.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.accentColor.opacity(0.14)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(coordinator.selectedTool.title)
                        .font(.system(size: 16, weight: .semibold))
                    Text(coordinator.selectedTool.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("On-Device")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.quaternary))
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 12)

            Divider()

            ScrollView {
                ToolboxToolDetailRouter(tool: coordinator.selectedTool, coordinator: coordinator)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
