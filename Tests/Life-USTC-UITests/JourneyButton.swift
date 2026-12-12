import XCTest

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
        button.tap()
        return true
    }

    @MainActor
    private func revealJourneyButton(_ button: XCUIElement) -> Bool {
        let present = button.exists || button.waitForExistence(timeout: 2)
        if present && button.isHittable { return true }
        for _ in 0..<8 {
            swipeUp()
            if button.exists && button.isHittable { return true }
        }
        for _ in 0..<8 {
            swipeDown()
            if button.exists && button.isHittable { return true }
        }
        return false
    }
}
