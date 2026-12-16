import XCTest

extension XCTestCase {
    /// Start the first live query now and count its cost against the same deadline as later polls.
    @MainActor
    @discardableResult
    func requireJourneyCondition(
        _ message: String, timeout: TimeInterval, condition: @escaping () -> Bool,
        file: StaticString = #filePath, line: UInt = #line
    ) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        let withinBudget = {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
            let satisfied = condition()
            return ProcessInfo.processInfo.systemUptime <= deadline && satisfied
        }
        if withinBudget() { return true }

        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in withinBudget() }, object: nil
        )
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0, XCTWaiter.wait(for: [ready], timeout: remaining) == .completed,
              ProcessInfo.processInfo.systemUptime <= deadline else {
            XCTFail(message, file: file, line: line)
            return false
        }
        return true
    }
}

extension XCUIApplication {
    /// Preserve the caller's selector and tap that same control exactly once.
    @MainActor
    @discardableResult
    func openJourneyButton(
        _ button: XCUIElement, named name: String,
        file: StaticString = #filePath, line: UInt = #line
    ) -> Bool {
        // A visible button already passed the live existence and hit tests.
        // Resolving a second filtered query can consume the entire wait budget.
        let visible = revealJourneyButton(button)
        guard visible || button.waitForExistence(timeout: 10) else {
            XCTFail("Missing control: \(name)", file: file, line: line)
            return false
        }

        let deadline = ProcessInfo.processInfo.systemUptime + 10
        if !visible || !button.isEnabled {
            let ready = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in
                    button.exists && button.isEnabled && self.journeyButtonIsHittable(button)
                },
                object: button
            )
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0, XCTWaiter.wait(for: [ready], timeout: remaining) == .completed else {
                XCTFail("Unavailable control: \(name)", file: file, line: line)
                return false
            }
        }
        guard ProcessInfo.processInfo.systemUptime <= deadline else {
            XCTFail("Control became ready after the deadline: \(name)", file: file, line: line)
            return false
        }
        button.tap()
        return true
    }

    @MainActor
    func revealJourneyButton(_ button: XCUIElement) -> Bool {
        let present = button.exists || button.waitForExistence(timeout: 2)
        if present && journeyButtonIsHittable(button) { return true }
        for _ in 0..<8 {
            swipeUp()
            if button.exists && journeyButtonIsHittable(button) { return true }
        }
        for _ in 0..<8 {
            swipeDown()
            if button.exists && journeyButtonIsHittable(button) { return true }
        }
        return false
    }

    @MainActor
    private func journeyButtonIsHittable(_ button: XCUIElement) -> Bool {
        // An offscreen SwiftUI row can exist in accessibility before it has an activation point.
        let buttonFrame = button.frame
        return buttonFrame.midX.isFinite && buttonFrame.midY.isFinite
            && buttonFrame.width > 0 && buttonFrame.height > 0 && frame.intersects(buttonFrame)
            && button.isHittable
    }
}
