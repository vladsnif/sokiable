import XCTest
@testable import Sokiable

/// Same scenarios and expected values as windows/Sokiable.Core.Tests/SrsTests.cs.
final class SrsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_000_000)
    private let new = SRS.State(interval: 0, ease: 2.5, reps: 0, lapses: 0)

    func testGoodAnswersGrowTheInterval() {
        var s = new
        var intervals: [Double] = []
        for _ in 0..<4 {
            s = SRS.next(s, .good, now: now).0
            intervals.append(s.interval)
        }
        XCTAssertEqual(intervals, [1, 3, 8, 20])
    }

    func testAgainResetsAndReturnsInAMinute() {
        let (s, _) = SRS.next(new, .good, now: now)
        let (again, due) = SRS.next(s, .again, now: now)
        XCTAssertEqual(again.reps, 0)
        XCTAssertEqual(again.lapses, 1)
        XCTAssertEqual(due, now.addingTimeInterval(60))
        XCTAssertLessThan(again.ease, s.ease)
    }

    func testEasyIsAlwaysLongerThanGood() {
        var s = new
        for _ in 0..<5 {
            XCTAssertGreaterThan(SRS.next(s, .easy, now: now).0.interval, SRS.next(s, .good, now: now).0.interval)
            s = SRS.next(s, .good, now: now).0
        }
    }

    func testLabels() {
        XCTAssertEqual(SRS.Grade.allCases.map { SRS.label(new, $0) }, ["1m", "1d", "1d", "4d"])
    }
}
