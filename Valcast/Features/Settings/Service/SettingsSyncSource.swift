import Foundation
import OSLog

@MainActor
final class SettingsSyncSource: SyncSource {
    private static let logger = Logger(subsystem: "com.rovapin.valcast", category: "CloudSync")

    let id = SyncSourceID.settings
    private let bindings: [String: SettingsFileBinding]
    private let commit: () -> [SettingsFileIssue]
    private let settings: AppSettings

    init(bindings: [SettingsFileBinding], commit: @escaping () -> [SettingsFileIssue], settings: AppSettings)
    {
        self.bindings = Dictionary(
            uniqueKeysWithValues: bindings.filter { SyncSettingScope.category(of: $0.key) != nil }
                .map { ($0.key.rawValue, $0) })
        self.commit = commit
        self.settings = settings
    }

    func observe() {
        _ = settings.launchAtLogin
        _ = settings.colorPickerFormat
        _ = settings.extensionPackageManager
        _ = settings.extensionCustomSearchPaths
        _ = settings.scriptCommandDirectories
        _ = settings.keepAwakeClosedLidDefault
        _ = settings.allowedDeepLinks
        for binding in bindings.values { _ = binding.read() }
    }

    func snapshot() async -> [String: String]? {
        var versions: [String: String] = [:]
        let allKeys = bindings.keys + [SyncSettingScope.launchAtLoginKey]
            + SyncSettingScope.extraOtherSettingKeys
        for key in allKeys {
            versions[key] = payload(key).map(SyncVersion.of)
        }
        return versions
    }

    func payload(for key: String) async -> Data? {
        payload(key)
    }

    func apply(_ changes: SyncChanges) async -> Set<String> {
        var issues: [SettingsFileIssue] = []
        for (key, payload) in changes.upserts {
            if applyExtraSetting(key, payload: payload) { continue }
            guard
                let binding = bindings[key],
                let value = (try? SettingsFileFormat.parse(payload))?.values[binding.key]
            else { continue }
            issues += binding.write(value)
        }
        issues += commit()
        if let summary = SettingsFileIssue.summary(issues) {
            Self.logger.notice("Synced settings kept this Mac's value: \(summary, privacy: .public)")
        }
        return []
    }

    private func applyExtraSetting(_ key: String, payload: Data) -> Bool {
        switch key {
        case SyncSettingScope.launchAtLoginKey:
            if let enabled = SyncPayload.decode(Bool.self, from: payload),
                enabled != settings.launchAtLogin
            {
                settings.launchAtLogin = enabled
            }
            return true
        case "colorPicker.format":
            if let value = SyncPayload.decode(String.self, from: payload),
                value != settings.colorPickerFormat
            {
                settings.colorPickerFormat = value
            }
            return true
        case "extensions.packageManager":
            if let raw = SyncPayload.decode(String.self, from: payload),
                let value = ExtensionPackageManager(rawValue: raw),
                value != settings.extensionPackageManager
            {
                settings.extensionPackageManager = value
            }
            return true
        case "extensions.customSearchPaths":
            if let value = SyncPayload.decode([String].self, from: payload),
                value != settings.extensionCustomSearchPaths
            {
                settings.extensionCustomSearchPaths = value
            }
            return true
        case "scriptCommands.directories":
            if let value = SyncPayload.decode([String].self, from: payload),
                value != settings.scriptCommandDirectories
            {
                settings.scriptCommandDirectories = value
            }
            return true
        case "keepAwake.closedLidDefault":
            if let value = SyncPayload.decode(Bool.self, from: payload),
                value != settings.keepAwakeClosedLidDefault
            {
                settings.keepAwakeClosedLidDefault = value
            }
            return true
        case "general.allowedDeepLinks":
            if let value = SyncPayload.decode([String].self, from: payload),
                value != settings.allowedDeepLinks
            {
                settings.allowedDeepLinks = value
            }
            return true
        default:
            return false
        }
    }

    private func payload(_ key: String) -> Data? {
        switch key {
        case SyncSettingScope.launchAtLoginKey: return SyncPayload.encode(settings.launchAtLogin)
        case "colorPicker.format": return SyncPayload.encode(settings.colorPickerFormat)
        case "extensions.packageManager":
            return SyncPayload.encode(settings.extensionPackageManager.rawValue)
        case "extensions.customSearchPaths":
            return SyncPayload.encode(settings.extensionCustomSearchPaths)
        case "scriptCommands.directories":
            return SyncPayload.encode(settings.scriptCommandDirectories)
        case "keepAwake.closedLidDefault":
            return SyncPayload.encode(settings.keepAwakeClosedLidDefault)
        case "general.allowedDeepLinks":
            return SyncPayload.encode(settings.allowedDeepLinks)
        default:
            guard let binding = bindings[key] else { return nil }
            return SettingsFileFormat.render([binding.key: binding.read()])
        }
    }
}
