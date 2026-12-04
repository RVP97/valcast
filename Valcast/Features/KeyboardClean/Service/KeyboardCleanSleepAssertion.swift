import Foundation
import IOKit.pwr_mgt

/// Prevents display sleep while cleaning lock is active so the Unlock button stays visible.
@MainActor
final class KeyboardCleanSleepAssertion {
    private var assertionID = IOPMAssertionID(kIOPMNullAssertionID)

    isolated deinit {
        release()
    }

    func acquire() {
        guard assertionID == IOPMAssertionID(kIOPMNullAssertionID) else { return }
        var id = IOPMAssertionID(kIOPMNullAssertionID)
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Valcast Keyboard Clean" as CFString,
            &id
        )
        if result == kIOReturnSuccess {
            assertionID = id
        }
    }

    func release() {
        guard assertionID != IOPMAssertionID(kIOPMNullAssertionID) else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = IOPMAssertionID(kIOPMNullAssertionID)
    }
}
