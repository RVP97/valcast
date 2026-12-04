import AppKit
import Foundation
import Synchronization

/// Runs the official signed `op` CLI off-main with biometric unlock and zero disk caching of secrets.
enum OnePasswordClient {
    enum Failure: Error, LocalizedError, Equatable {
        case cliNotFound
        case appIntegrationDisabled
        case unauthorized
        case timedOut
        case noOTP
        case commandFailed(String)

        var errorDescription: String? {
            switch self {
            case .cliNotFound:
                String(localized: "1Password CLI (`op`) was not found. Install it with `brew install 1password-cli`.")
            case .appIntegrationDisabled:
                String(localized: "Turn on “Integrate with 1Password CLI” in 1Password ▸ Settings ▸ Developer.")
            case .unauthorized:
                String(localized: "1Password unlock was cancelled or timed out.")
            case .timedOut:
                String(localized: "1Password took too long to respond.")
            case .noOTP:
                String(localized: "This item does not have a one-time password.")
            case .commandFailed(let detail):
                detail.isEmpty ? String(localized: "1Password CLI returned an error.") : detail
            }
        }
    }

    private static let defaultSearchPaths = [
        "/opt/homebrew/bin/op",
        "/usr/local/bin/op",
        "/usr/bin/op"
    ]

    static func locateExecutable(customPath: String?) -> URL? {
        let fm = FileManager.default
        if let custom = customPath?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            let expanded = (custom as NSString).expandingTildeInPath
            if fm.isExecutableFile(atPath: expanded) {
                return URL(filePath: expanded, directoryHint: .notDirectory)
            }
        }
        for path in defaultSearchPaths where fm.isExecutableFile(atPath: path) {
            return URL(filePath: path, directoryHint: .notDirectory)
        }
        return nil
    }

    @MainActor
    static var isDesktopAppInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.1password.1password") != nil
    }

    @concurrent
    static func cliVersion(executable: URL) async -> String? {
        guard let output = try? await run(executable: executable, arguments: ["--version"], timeout: 5) else {
            return nil
        }
        let version = (String(bytes: output, encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return version.isEmpty ? nil : version
    }

    @concurrent
    static func listAccounts(executable: URL) async throws -> [OnePasswordAccount] {
        let data = try await run(executable: executable, arguments: ["account", "list", "--format=json"], timeout: 10)
        return try OnePasswordParser.parseAccounts(from: data)
    }

    @concurrent
    static func listItems(executable: URL, account: String?) async throws -> [OnePasswordItemSummary] {
        var args = ["item", "list", "--format=json"]
        if let account, !account.isEmpty {
            args.append(contentsOf: ["--account", account])
        }
        let data = try await run(executable: executable, arguments: args, timeout: 30)
        return try OnePasswordParser.parseSummaries(from: data)
    }

    @concurrent
    static func fetchDetail(
        executable: URL, itemID: String, vaultID: String, account: String?
    ) async throws -> OnePasswordItemDetail {
        var args = ["item", "get", itemID, "--vault", vaultID, "--format=json"]
        if let account, !account.isEmpty {
            args.append(contentsOf: ["--account", account])
        }
        let data = try await run(executable: executable, arguments: args, timeout: 20)
        return try OnePasswordParser.parseDetail(from: data)
    }

    @concurrent
    static func fetchOTP(
        executable: URL, itemID: String, vaultID: String, account: String?
    ) async throws -> String {
        var args = ["item", "get", itemID, "--vault", vaultID, "--otp"]
        if let account, !account.isEmpty {
            args.append(contentsOf: ["--account", account])
        }
        let data = try await run(executable: executable, arguments: args, timeout: 20)
        let code = (String(bytes: data, encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { throw Failure.noOTP }
        return code
    }

    @concurrent
    private static func run(executable: URL, arguments: [String], timeout: TimeInterval) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            var env = ProcessInfo.processInfo.environment
            // Use 1Password desktop app biometric IPC; never prompt for master password on stdin.
            env["OP_BIOMETRIC_UNLOCK_ENABLED"] = "true"
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            process.environment = env

            let stdout = Pipe()
            let stderr = Pipe()
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = stdout
            process.standardError = stderr

            let resumed = Mutex(false)
            let outBuffer = Mutex(Data())
            let errBuffer = Mutex(Data())

            let finish: @Sendable (Result<Data, Error>) -> Void = { result in
                let shouldResume = resumed.withLock { done in
                    guard !done else { return false }
                    done = true
                    return true
                }
                if shouldResume {
                    continuation.resume(with: result)
                }
            }

            stdout.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    outBuffer.withLock { $0.append(chunk) }
                }
            }
            stderr.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    errBuffer.withLock { $0.append(chunk) }
                }
            }

            let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
            timer.schedule(deadline: .now() + timeout)
            timer.setEventHandler {
                if process.isRunning { process.terminate() }
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                finish(.failure(Failure.timedOut))
            }
            timer.resume()

            process.terminationHandler = { proc in
                timer.cancel()
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                let tailOut = stdout.fileHandleForReading.readDataToEndOfFile()
                let tailErr = stderr.fileHandleForReading.readDataToEndOfFile()
                let outData = outBuffer.withLock { data -> Data in
                    data.append(tailOut)
                    return data
                }
                let errData = errBuffer.withLock { data -> Data in
                    data.append(tailErr)
                    return data
                }
                if proc.terminationStatus == 0 {
                    finish(.success(outData))
                } else {
                    let errText = (String(bytes: errData, encoding: .utf8) ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    finish(.failure(classifyError(errText)))
                }
            }

            do {
                try process.run()
            } catch {
                timer.cancel()
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                finish(.failure(Failure.cliNotFound))
            }
        }
    }

    private static func classifyError(_ message: String) -> Failure {
        let lower = message.lowercased()
        if lower.contains("not enabled") || lower.contains("integrate with 1password cli")
            || lower.contains("cannot connect to 1password app") || lower.contains("no accounts")
        {
            return .appIntegrationDisabled
        }
        if lower.contains("canceled") || lower.contains("cancelled") || lower.contains("not signed in")
            || lower.contains("authentication") || lower.contains("locked")
        {
            return .unauthorized
        }
        if lower.contains("no otp") || lower.contains("doesn't have a one-time password") {
            return .noOTP
        }
        return .commandFailed(message)
    }
}
