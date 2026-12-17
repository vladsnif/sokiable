import XCTest

@testable import Sokiable

final class DictionaryLocationTests: XCTestCase {
    private let user = URL(fileURLWithPath: "/u/Sokiable")
    private let bundled = URL(fileURLWithPath: "/Applications/Sokiable.app/Contents/Resources")

    func testUserCopyWins() {
        let url = DictionaryLocation.resolve(userFolder: user, bundledFolder: bundled) { _ in true }
        XCTAssertEqual(url.path, "/u/Sokiable/dict.sqlite")
    }

    func testFallsBackToBundled() {
        let url = DictionaryLocation.resolve(userFolder: user, bundledFolder: bundled) { $0.hasPrefix("/Applications") }
        XCTAssertEqual(url.path, "/Applications/Sokiable.app/Contents/Resources/dict.sqlite")
    }

    func testNoneFoundPointsAtUserFolder() {
        let url = DictionaryLocation.resolve(userFolder: user, bundledFolder: nil) { _ in false }
        XCTAssertEqual(url.path, "/u/Sokiable/dict.sqlite")
    }
}
