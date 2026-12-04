import Foundation

/// Syncs AI provider configs, enabled CLIs, default model, and Quick Action model choices.
@MainActor
final class AIProvidersSyncSource: SyncSource {
    private struct Routing: Codable, Equatable {
        var defaultModel: AIModelSelection?
        var installedProviders: [InstalledAIKind]
        var disabledRoutes: [String]
        var shownModels: [String: [String]]
        var quickActionModel: AIModelSelection?
        var quickActionModelOverrides: [String: AIModelSelection]
    }

    private static let routingKey = "routing"
    private static let connectionPrefix = "connection:"

    let id = SyncSourceID.aiProviders
    private let aiSettings: AISettingsStore
    private let quickActionSettings: QuickActionSettingsStore

    init(aiSettings: AISettingsStore, quickActionSettings: QuickActionSettingsStore) {
        self.aiSettings = aiSettings
        self.quickActionSettings = quickActionSettings
    }

    func observe() {
        _ = aiSettings.connections
        _ = aiSettings.defaultModel
        _ = aiSettings.enabledInstalledProviders
        _ = aiSettings.disabledRoutes
        _ = aiSettings.shownModels
        _ = quickActionSettings.model
        _ = quickActionSettings.modelOverrides
    }

    func snapshot() async -> [String: String]? {
        var versions: [String: String] = [:]
        if let data = SyncPayload.encode(currentRouting()) {
            versions[Self.routingKey] = SyncVersion.of(data)
        }
        for connection in aiSettings.connections {
            let key = Self.connectionPrefix + connection.id.uuidString.lowercased()
            if let data = SyncPayload.encode(connection) {
                versions[key] = SyncVersion.of(data)
            }
        }
        return versions
    }

    func payload(for key: String) async -> Data? {
        if key == Self.routingKey { return SyncPayload.encode(currentRouting()) }
        guard key.hasPrefix(Self.connectionPrefix),
            let id = UUID(uuidString: String(key.dropFirst(Self.connectionPrefix.count))),
            let connection = aiSettings.connection(id: id)
        else { return nil }
        return SyncPayload.encode(connection)
    }

    func apply(_ changes: SyncChanges) async -> Set<String> {
        for (key, data) in changes.upserts where key.hasPrefix(Self.connectionPrefix) {
            guard let connection = SyncPayload.decode(AIConnection.self, from: data) else { continue }
            aiSettings.save(connection)
        }
        for key in changes.deletions where key.hasPrefix(Self.connectionPrefix) {
            guard let id = UUID(uuidString: String(key.dropFirst(Self.connectionPrefix.count))) else {
                continue
            }
            aiSettings.removeConnection(id: id)
        }
        if let data = changes.upserts[Self.routingKey],
            let incoming = SyncPayload.decode(Routing.self, from: data)
        {
            aiSettings.applySyncedRouting(
                defaultModel: incoming.defaultModel,
                installedProviders: Set(incoming.installedProviders),
                disabledRoutes: Set(incoming.disabledRoutes),
                shownModels: incoming.shownModels)
            quickActionSettings.applySyncedModels(
                model: incoming.quickActionModel,
                overrides: incoming.quickActionModelOverrides)
        }
        return []
    }

    private func currentRouting() -> Routing {
        Routing(
            defaultModel: aiSettings.defaultModel,
            installedProviders: aiSettings.enabledInstalledProviders.sorted { $0.rawValue < $1.rawValue },
            disabledRoutes: aiSettings.disabledRoutes.sorted(),
            shownModels: aiSettings.shownModels,
            quickActionModel: quickActionSettings.model,
            quickActionModelOverrides: quickActionSettings.modelOverrides)
    }
}
