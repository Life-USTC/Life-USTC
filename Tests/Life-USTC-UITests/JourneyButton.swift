import XCTest

extension XCTestCase {
    @MainActor
    @discardableResult
    func requireJourneyCondition(
        _ message: String, timeout: TimeInterval, condition: @escaping () -> Bool,
        file: StaticString = #filePath, line: UInt = #line
    ) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        guard journeyCondition(before: deadline, condition) else {
            XCTFail(message, file: file, line: line)
            return false
        }
        return true
    }

    /// Start the first live query now and count its cost against the same deadline as later polls.
    @MainActor
    func journeyCondition(before deadline: TimeInterval, _ condition: @escaping () -> Bool) -> Bool {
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
        return remaining > 0 && XCTWaiter.wait(for: [ready], timeout: remaining) == .completed
            && ProcessInfo.processInfo.systemUptime <= deadline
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
        let visible = revealedJourneyButton(button)
        guard visible != nil || button.waitForExistence(timeout: 10) else {
            XCTFail("Missing control: \(name)", file: file, line: line)
            return false
        }

        // As before, the ten seconds start after scrolling and the live hit test.
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        let enabled = visible.map { journeyButtonIsEnabled(button, matching: $0) } ?? false
        if !enabled {
            let ready = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in
                    button.exists && self.hittableJourneyButton(button)?.isEnabled == true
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
        revealedJourneyButton(button) != nil
    }

    @MainActor
    private func revealedJourneyButton(_ button: XCUIElement) -> XCUIElementSnapshot? {
        let present = button.exists || button.waitForExistence(timeout: 2)
        if present, let state = hittableJourneyButton(button) { return state }
        for _ in 0..<8 {
            swipeUp()
            if button.exists, let state = hittableJourneyButton(button) { return state }
        }
        for _ in 0..<8 {
            swipeDown()
            if button.exists, let state = hittableJourneyButton(button) { return state }
        }
        return nil
    }

    @MainActor
    private func hittableJourneyButton(_ button: XCUIElement) -> XCUIElementSnapshot? {
        guard let state = try? button.snapshot() else { return nil }
        // An offscreen SwiftUI row can exist in accessibility before it has an activation point.
        let buttonFrame = state.frame
        guard buttonFrame.midX.isFinite, buttonFrame.midY.isFinite,
              buttonFrame.width > 0, buttonFrame.height > 0, frame.intersects(buttonFrame),
              button.isHittable else { return nil }
        return state
    }

    @MainActor
    private func journeyButtonIsEnabled(_ button: XCUIElement, matching visible: XCUIElementSnapshot) -> Bool {
        // Read fresh state after the hit test without resolving a slow filtered query again.
        // Only use an unambiguous match to the original control. Otherwise ask the selector.
        guard !visible.identifier.isEmpty, let application = try? snapshot() else { return button.isEnabled }
        var pending = application.children
        var match: XCUIElementSnapshot?
        while let node = pending.popLast() {
            if node.elementType == .button && node.identifier == visible.identifier {
                guard match == nil else { return button.isEnabled }
                match = node
            }
            pending.append(contentsOf: node.children)
        }
        guard let match, match.frame == visible.frame, match.label == visible.label else { return button.isEnabled }
        return match.isEnabled
    }
}
