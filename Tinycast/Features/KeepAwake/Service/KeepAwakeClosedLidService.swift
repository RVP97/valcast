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
    private let log = Logger(subsystem: "com.tinycast", category: "KeepAwakeClosedLid")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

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
        try await daemonService.unregister()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Reads the live system `SleepDisabled` value from `pmset -g` rather than trusting local state.
    func readSystemSleepDisabled() async -> Bool? {
        await Self.runPmsetRead()
    }

    func setSleepDisabled(_ disabled: Bool) async -> Outcome {
        if daemonStatus == .enabled {
            let xpcResult = await callDaemon(setSleepDisabled: disabled)
            if xpcResult == .succeeded {
                isOwnedByUs = disabled
                return .succeeded
            }
            log.warning("KeepAwake daemon XPC failed; falling back to administrator prompt")
        }

        let fallback = await Self.runAdminAppleScript(disablesleep: disabled)
        if fallback == .succeeded {
            isOwnedByUs = disabled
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

    private func callDaemon(setSleepDisabled disabled: Bool) async -> Outcome {
        let machService = KeepAwakeDaemonConfig.machServiceName
        return await withCheckedContinuation { continuation in
            let connection = NSXPCConnection(
                machServiceName: machService, options: .privileged)
            let state = ContinuationGate(continuation: continuation, connection: connection)
            connection.remoteObjectInterface = NSXPCInterface(
                with: KeepAwakeDaemonProtocol.self)
            connection.invalidationHandler = {
                state.finish(.failed("Helper connection invalidated"))
            }
            connection.interruptionHandler = {
                state.finish(.failed("Helper connection interrupted"))
            }
            connection.resume()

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

    @concurrent
    private static func runAdminAppleScript(disablesleep: Bool) async -> Outcome {
        let arg = disablesleep ? "1" : "0"
        let source = "do shell script \"/usr/bin/pmset -a disablesleep \(arg)\" with administrator privileges"
        guard let script = NSAppleScript(source: source) else {
            return .failed("Couldn't build privilege script")
        }
        var errorInfo: NSDictionary?
        _ = script.executeAndReturnError(&errorInfo)
        guard let errorInfo else { return .succeeded }
        if let code = errorInfo[NSAppleScript.errorNumber] as? Int, code == -128 {
            return .cancelled
        }
        let message =
            (errorInfo[NSAppleScript.errorMessage] as? String)
            ?? "Administrator authorization failed"
        return .failed(message)
    }
}

/// Ensures an XPC callback or timeout resumes its continuation and invalidates the connection once.
private final class ContinuationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<KeepAwakeClosedLidService.Outcome, Never>?
    private var connection: NSXPCConnection?

    init(
        continuation: CheckedContinuation<KeepAwakeClosedLidService.Outcome, Never>,
        connection: NSXPCConnection
    ) {
        self.continuation = continuation
        self.connection = connection
    }

    func finish(_ outcome: KeepAwakeClosedLidService.Outcome) {
        lock.lock()
        let pending = continuation
        let activeConnection = connection
        continuation = nil
        connection = nil
        lock.unlock()
        activeConnection?.invalidate()
        pending?.resume(returning: outcome)
    }
}
