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
                predicate: NSPredicate(format: "enabled == true AND hittable == true"),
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
    func revealJourneyButton(_ button: XCUIElement, showing content: (() -> Bool)? = nil) -> Bool {
        func visible() -> Bool {
            button.isHittable && (content?() ?? true)
        }
        let present = button.exists || button.waitForExistence(timeout: 2)
        if present && visible() { return true }
        // Back can restore a row with the label above the visible part of the list.
        let downFirst = content != nil && present && button.frame.midY < frame.midY
        for down in [downFirst, !downFirst] {
            for _ in 0..<8 {
                if down { swipeDown() } else { swipeUp() }
                if button.exists && visible() { return true }
            }
        }
        return false
    }
}
