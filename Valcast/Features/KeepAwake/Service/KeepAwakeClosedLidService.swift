import Foundation
import ServiceManagement
import os

/// Manages `pmset -a disablesleep` via the privileged SMAppService daemon or AppleScript fallback.
@MainActor
final class KeepAwakeClosedLidService {
    enum Outcome: Equatable, Sendable {
        case succeeded
        case cancelled
        case failed(String)
    }

    private static let ownedKey = "keepAwake.closedLidOwned"
    private static let heatWarningKey = "keepAwake.closedLidHeatWarningShown"
    private static let xpcTimeout: Duration = .seconds(5)

    private let defaults: UserDefaults
    private let log = Logger(subsystem: "com.rovapin.valcast", category: "KeepAwakeClosedLid")
    private var leaseConnection: NSXPCConnection?
    private var serialTail: Task<Void, Never>?
    private var pendingCount = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasPendingChange: Bool { pendingCount > 0 }

    var isOwnedByUs: Bool {
        get { defaults.bool(forKey: Self.ownedKey) }
        set { defaults.set(newValue, forKey: Self.ownedKey) }
    }

    var hasShownBatteryHeatWarning: Bool {
        get { defaults.bool(forKey: Self.heatWarningKey) }
        set { defaults.set(newValue, forKey: Self.heatWarningKey) }
    }

    var daemonService: SMAppService {
        SMAppService.daemon(plistName: KeepAwakeDaemonConfig.plistName)
    }

    var daemonStatus: SMAppService.Status {
        daemonService.status
    }

    func registerDaemon() throws -> SMAppService.Status {
        try daemonService.register()
        return daemonService.status
    }

    func unregisterDaemon() async throws {
        dropLeaseConnection()
        try await daemonService.unregister()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Reads the live system `SleepDisabled` value from `pmset -g` rather than trusting local state.
    func readSystemSleepDisabled() async -> Bool? {
        await Self.runPmsetRead()
    }

    /// Serializes `pmset` transitions and persists ownership before enabling so crash recovery never misses a race.
    func setSleepDisabled(_ disabled: Bool, allowAdminPrompt: Bool = true) async -> Outcome {
        pendingCount += 1
        defer { pendingCount -= 1 }
        let prior = serialTail
        let operation = Task { @MainActor [weak self] () -> Outcome in
            await prior?.value
            guard let self else { return .failed("Service released") }
            return await self.performSetSleepDisabled(disabled, allowAdminPrompt: allowAdminPrompt)
        }
        serialTail = Task { @MainActor in
            _ = await operation.value
        }
        return await operation.value
    }

    private func performSetSleepDisabled(_ disabled: Bool, allowAdminPrompt: Bool) async -> Outcome {
        let wasOwnedBefore = isOwnedByUs
        if disabled {
            isOwnedByUs = true
        }

        if daemonStatus == .enabled {
            let xpcResult = await callDaemon(setSleepDisabled: disabled)
            if xpcResult == .succeeded {
                if !disabled {
                    dropLeaseConnection()
                    isOwnedByUs = false
                }
                return .succeeded
            }
            dropLeaseConnection()
            log.warning("KeepAwake daemon XPC failed")
        } else if !disabled {
            dropLeaseConnection()
        }

        guard allowAdminPrompt else {
            if disabled {
                let live = await readSystemSleepDisabled()
                if live != true { isOwnedByUs = wasOwnedBefore }
            }
            return .failed("Helper unavailable during shutdown")
        }

        let fallback = await Self.runAdminPrompt(disablesleep: disabled)
        if fallback == .succeeded {
            isOwnedByUs = disabled
            return .succeeded
        }
        if disabled {
            let live = await readSystemSleepDisabled()
            if live != true { isOwnedByUs = wasOwnedBefore }
        }
        return fallback
    }

    /// Restores `disablesleep 0` if a prior crash left our marker set and `pmset -g` agrees.
    func recoverAfterCrashIfNeeded() async -> Bool {
        guard isOwnedByUs else { return false }
        let liveDisabled = await readSystemSleepDisabled()
        if liveDisabled == false {
            isOwnedByUs = false
            return false
        }
        let result = await setSleepDisabled(false)
        if result == .succeeded {
            isOwnedByUs = false
            return true
        }
        return false
    }

    private func dropLeaseConnection() {
        leaseConnection?.invalidationHandler = nil
        leaseConnection?.interruptionHandler = nil
        leaseConnection?.invalidate()
        leaseConnection = nil
    }

    private func ensureLeaseConnection() -> NSXPCConnection {
        if let existing = leaseConnection {
            return existing
        }
        let connection = NSXPCConnection(
            machServiceName: KeepAwakeDaemonConfig.machServiceName, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: KeepAwakeDaemonProtocol.self)
        connection.invalidationHandler = { [weak self, weak connection] in
            Task { @MainActor [weak self, weak connection] in
                guard let self, let connection, self.leaseConnection === connection else { return }
                self.leaseConnection = nil
            }
        }
        connection.interruptionHandler = { [weak self, weak connection] in
            Task { @MainActor [weak self, weak connection] in
                guard let self, let connection, self.leaseConnection === connection else { return }
                self.dropLeaseConnection()
            }
        }
        connection.resume()
        leaseConnection = connection
        return connection
    }

    private func callDaemon(setSleepDisabled disabled: Bool) async -> Outcome {
        let connection = ensureLeaseConnection()
        return await withCheckedContinuation { continuation in
            let state = ContinuationGate(continuation: continuation)

            Task {
                try? await Task.sleep(for: Self.xpcTimeout)
                state.finish(.failed("Helper timed out"))
            }

            let proxy = connection.remoteObjectProxyWithErrorHandler { error in
                state.finish(.failed(error.localizedDescription))
            } as? KeepAwakeDaemonProtocol

            guard let proxy else {
                state.finish(.failed("Helper proxy unavailable"))
                return
            }
            proxy.setSleepDisabled(disabled) { success, errorMessage in
                if success {
                    state.finish(.succeeded)
                } else {
                    state.finish(.failed(errorMessage ?? "pmset failed"))
                }
            }
        }
    }

    @concurrent
    private static func runPmsetRead() async -> Bool? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            let exit = try process.runObservingExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            exit.wait()
            guard process.terminationStatus == 0,
                let text = String(data: data, encoding: .utf8)
            else { return nil }
            return PmsetParser.isSleepDisabled(in: text)
        } catch {
            return nil
        }
    }

    /// Runs `osascript` in a child process so authorization never touches `NSAppleScript` off-main.
    @concurrent
    private static func runAdminPrompt(disablesleep: Bool) async -> Outcome {
        let arg = disablesleep ? "1" : "0"
        let source = "do shell script \"/usr/bin/pmset -a disablesleep \(arg)\" with administrator privileges"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let errPipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errPipe
        do {
            let exit = try process.runObservingExit()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            exit.wait()
            if process.terminationStatus == 0 {
                return .succeeded
            }
            let message = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if message.contains("-128") {
                return .cancelled
            }
            return .failed(message.isEmpty ? "Administrator authorization failed" : message)
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}

/// Ensures an XPC callback or timeout resumes its continuation once.
private final class ContinuationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<KeepAwakeClosedLidService.Outcome, Never>?

    init(continuation: CheckedContinuation<KeepAwakeClosedLidService.Outcome, Never>) {
        self.continuation = continuation
    }

    func finish(_ outcome: KeepAwakeClosedLidService.Outcome) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: outcome)
    }
}
