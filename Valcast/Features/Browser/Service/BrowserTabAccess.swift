import AppKit
import OSLog

private let logger = Logger(subsystem: "Valcast", category: "BrowserTabs")

/// Lists, focuses and closes browser tabs over Apple Events; never launches a browser.
enum BrowserTabAccess {
    struct Listing: Sendable {
        var items: [BrowserItem] = []
        var notices: [BrowserNotice] = []
    }

    enum Outcome: Sendable {
        case done
        case denied
        case failed
    }

    /// AppleScript's `missing value`, which Safari reports as the URL of a blank tab.
    private static let missingValue: OSType = 0x6D73_6E67
    private static let integerType: DescType = 0x6C6F_6E67

    @MainActor
    static func running(_ browsers: [BrowserApp]) -> [BrowserApp] {
        browsers.filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID).isEmpty
        }
    }

    /// One browser at a time: a consent prompt blocks its script until the user answers.
    @concurrent
    static func list(_ browsers: [BrowserApp]) async -> Listing {
        var listing = Listing()
        for browser in browsers {
            guard !Task.isCancelled else { break }
            switch execute(BrowserTabScript.listing(browser)) {
            case .success(let descriptor):
                listing.items += BrowserTabScript.items(browser, windows: records(descriptor))
            case .failure(.denied):
                listing.notices.append(BrowserNotice(browser: browser, reason: .automationDenied))
            case .failure(.failed):
                continue
            }
        }
        return listing
    }

    /// Skips every browser not already allowed, so a launcher summon never raises a consent prompt.
    @concurrent
    static func listAuthorized(_ browsers: [BrowserApp]) async -> Listing {
        await list(browsers.filter(isAuthorized))
    }

    private nonisolated static func isAuthorized(_ browser: BrowserApp) -> Bool {
        let target = NSAppleEventDescriptor(bundleIdentifier: browser.bundleID)
        guard let address = target.aeDesc else { return false }
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, false) == noErr
    }

    @concurrent
    static func perform(_ source: String) async -> Outcome {
        switch execute(source) {
        case .success: .done
        case .failure(let error): error == .denied ? .denied : .failed
        }
    }

    private enum ScriptError: Error, Equatable {
        case denied
        case failed
    }

    /// Compiled per call: an `NSAppleScript` is not `Sendable`, so none outlives its thread.
    private nonisolated static func execute(
        _ source: String
    ) -> Result<NSAppleEventDescriptor, ScriptError> {
        guard let script = NSAppleScript(source: source) else { return .failure(.failed) }
        var errorInfo: NSDictionary?
        let result = script.executeAndReturnError(&errorInfo)
        guard let errorInfo else { return .success(result) }
        let code = errorInfo[NSAppleScript.errorNumber] as? Int ?? 0
        if code == BrowserNotice.automationDeniedError { return .failure(.denied) }
        let message = errorInfo[NSAppleScript.errorMessage] as? String ?? ""
        logger.error("Browser script failed (\(code)): \(message, privacy: .public)")
        return .failure(.failed)
    }

    private nonisolated static func records(
        _ descriptor: NSAppleEventDescriptor
    ) -> [BrowserTabScript.WindowRecord] {
        elements(of: descriptor).compactMap { window in
            let fields = elements(of: window)
            guard fields.count == 4 else { return nil }
            let titles = elements(of: fields[1]).map(text)
            let urls = elements(of: fields[2]).map(text)
            guard titles.count == urls.count else { return nil }
            let active = Int(fields[3].int32Value)
            return BrowserTabScript.WindowRecord(
                windowID: text(fields[0]), titles: titles, urls: urls,
                activeIndex: active > 0 ? active : nil)
        }
    }

    private nonisolated static func elements(
        of descriptor: NSAppleEventDescriptor
    ) -> [NSAppleEventDescriptor] {
        guard descriptor.numberOfItems > 0 else { return [] }
        return (1...descriptor.numberOfItems).compactMap { descriptor.atIndex($0) }
    }

    private nonisolated static func text(_ descriptor: NSAppleEventDescriptor) -> String {
        if descriptor.typeCodeValue == missingValue { return "" }
        if descriptor.descriptorType == integerType { return String(descriptor.int32Value) }
        return descriptor.stringValue ?? ""
    }
}
