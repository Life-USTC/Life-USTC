import UIKit
import XCTest
@testable import Life_USTC

final class AccountSymbolTests: XCTestCase {
    @MainActor
    func testAccountIconsResolveOnThisDevice() {
        for name in [AccountSymbol.profile, AccountSymbol.settings, AccountSymbol.files, AccountSymbol.signIn] {
            XCTAssertNotNil(UIImage(systemName: name), "Missing SF Symbol \(name)")
        }
    }
}
