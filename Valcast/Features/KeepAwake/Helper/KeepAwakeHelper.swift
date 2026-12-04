import Foundation
import Security

/// Serializes `pmset` calls and ties `disablesleep 1` to live client XPC connections.
private final class KeepAwakeLeaseTracker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.rovapin.valcast.keepawake.helper.pmset")
    private var leasedConnections: Set<ObjectIdentifier> = []
    private var activityToken: NSObjectProtocol?

    func setSleepDisabled(
        _ disabled: Bool, connectionID: ObjectIdentifier
    ) -> (success: Bool, errorText: String?) {
        queue.sync {
            let value = disabled ? "1" : "0"
            let result = runPmset(arguments: ["-a", "disablesleep", value])
            guard result.exitCode == 0 else {
                return (false, result.errorText)
            }
            if disabled {
                leasedConnections.insert(connectionID)
                if activityToken == nil {
                    activityToken = ProcessInfo.processInfo.beginActivity(
                        options: [.suddenTerminationDisabled, .automaticTerminationDisabled],
                        reason: "KeepAwake closed-lid lease")
                }
            } else {
                leasedConnections.removeAll()
                if let token = activityToken {
                    ProcessInfo.processInfo.endActivity(token)
                    activityToken = nil
                }
            }
            return (true, nil)
        }
    }

    func readSleepDisabled() -> (disabled: Bool?, errorText: String?) {
        queue.sync {
            let result = runPmset(arguments: ["-g"])
            guard result.exitCode == 0 else {
                return (nil, result.errorText)
            }
            guard let disabled = PmsetParser.isSleepDisabled(in: result.stdout) else {
                return (nil, "SleepDisabled state not found in pmset output")
            }
            return (disabled, nil)
        }
    }

    func connectionDidInvalidate(_ connectionID: ObjectIdentifier) {
        queue.async { [self] in
            guard leasedConnections.remove(connectionID) != nil, leasedConnections.isEmpty else {
                return
            }
            _ = runPmset(arguments: ["-a", "disablesleep", "0"])
            if let token = activityToken {
                ProcessInfo.processInfo.endActivity(token)
                activityToken = nil
            }
        }
    }

    private func runPmset(arguments: [String]) -> (exitCode: Int32, stdout: String, errorText: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        do {
            let exit = try process.runObservingExit()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            exit.wait()
            let stdout = String(data: outData, encoding: .utf8) ?? ""
            let stderr = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return (process.terminationStatus, stdout, stderr.isEmpty ? "pmset exited \(process.terminationStatus)" : stderr)
        } catch {
            return (-1, "", error.localizedDescription)
        }
    }
}

private final class KeepAwakeConnectionService: NSObject, KeepAwakeDaemonProtocol, @unchecked Sendable {
    private let connectionID: ObjectIdentifier
    private let tracker: KeepAwakeLeaseTracker

    init(connectionID: ObjectIdentifier, tracker: KeepAwakeLeaseTracker) {
        self.connectionID = connectionID
        self.tracker = tracker
    }

    func setSleepDisabled(_ disabled: Bool, reply: @escaping @Sendable (Bool, String?) -> Void) {
        let outcome = tracker.setSleepDisabled(disabled, connectionID: connectionID)
        reply(outcome.success, outcome.errorText)
    }

    func readSleepDisabled(reply: @escaping @Sendable (NSNumber?, String?) -> Void) {
        let outcome = tracker.readSleepDisabled()
        reply(outcome.disabled.map(NSNumber.init(value:)), outcome.errorText)
    }
}

private final class KeepAwakeDaemonDelegate: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    private let tracker = KeepAwakeLeaseTracker()
    private let clientRequirement: String?

    init(clientBundleID: String?, teamID: String?) {
        if let clientBundleID, !clientBundleID.isEmpty, let teamID, !teamID.isEmpty {
            let safeClient = clientBundleID.replacingOccurrences(of: "\"", with: "")
            let safeTeam = teamID.replacingOccurrences(of: "\"", with: "")
            clientRequirement =
                "anchor apple generic and identifier \"\(safeClient)\" and certificate leaf[subject.OU] = \"\(safeTeam)\""
        } else {
            clientRequirement = nil
        }
        super.init()
    }

    func listener(
        _ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection
    ) -> Bool {
        // Refuse every caller unless this daemon carries a verified Apple Developer Team ID.
        guard let clientRequirement else { return false }
        let connectionID = ObjectIdentifier(newConnection)
        newConnection.setCodeSigningRequirement(clientRequirement)
        newConnection.exportedInterface = NSXPCInterface(with: KeepAwakeDaemonProtocol.self)
        newConnection.exportedObject = KeepAwakeConnectionService(
            connectionID: connectionID, tracker: tracker)
        newConnection.invalidationHandler = { [tracker] in
            tracker.connectionDidInvalidate(connectionID)
        }
        newConnection.resume()
        return true
    }
}

private func ownTeamIdentifier() -> String? {
    var code: SecCode?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
    var staticCode: SecStaticCode?
    guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
        return nil
    }
    var info: CFDictionary?
    let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
    guard SecCodeCopySigningInformation(staticCode, flags, &info) == errSecSuccess,
        let dict = info as? [String: Any]
    else { return nil }
    return dict[kSecCodeInfoTeamIdentifier as String] as? String
}

@main
struct KeepAwakeHelperMain {
    static func main() {
        let info = Bundle.main.infoDictionary ?? [:]
        let serviceName =
            (info["CFBundleIdentifier"] as? String)
            ?? "com.rovapin.valcast.keepawake"
        let clientBundleID = info["KeepAwakeClientBundleIdentifier"] as? String
        let delegate = KeepAwakeDaemonDelegate(
            clientBundleID: clientBundleID, teamID: ownTeamIdentifier())
        let listener = NSXPCListener(machServiceName: serviceName)
        listener.delegate = delegate
        listener.resume()
        dispatchMain()
    }
}
