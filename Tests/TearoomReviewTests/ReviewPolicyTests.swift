import Foundation
import TearoomReview
import XCTest

/// The rating rule (tearoom-android-kit ADR-0006), as the Android kit's `ReviewPolicyTest`. Moved from Dahlia's
/// `ReviewPolicyTests`, plus the stored format and the calendar day.
final class ReviewPolicyTests: XCTestCase {
    private func opened(_ days: [Int], from r: ReviewRecord = ReviewRecord()) -> ReviewRecord {
        days.reduce(r) { ReviewPolicy.opened($0, today: $1) }
    }

    // MARK: - The rule

    func testNothingBeforeTheFirstOpening() {
        XCTAssertFalse(ReviewPolicy.due(ReviewRecord(), today: 100, build: 1))
    }

    func testTenDaysOverAtLeastSevenAsksTheFirstTime() {
        let r = opened(Array(0..<10))
        XCTAssertEqual(r.openingDays, 10)
        XCTAssertFalse(ReviewPolicy.due(opened(Array(0..<9)), today: 20, build: 1))
        XCTAssertTrue(ReviewPolicy.due(r, today: 9, build: 1))
    }

    func testADaySeenAgainCountsOnce() {
        XCTAssertEqual(opened([5, 5, 5]).openingDays, 1)
    }

    func testTenDaysWithinFewerThanSevenDaysWait() {
        // Not possible by the calendar, but the floor stays if the count changes: 10 days set, 6 waited.
        var r = opened(Array(0..<10))
        r.firstDay = 4
        XCTAssertFalse(ReviewPolicy.due(r, today: 9, build: 1))
    }

    func testAtMostOncePerBuild() {
        let r = ReviewPolicy.asked(opened(Array(0..<10)), build: 3, today: 10)
        XCTAssertEqual(r.prompts, 1)
        XCTAssertEqual(r.days, [])
        // Even long after, the same build never asks again.
        let later = opened(Array(100..<130), from: r)
        XCTAssertFalse(ReviewPolicy.due(later, today: 200, build: 3))
        XCTAssertTrue(ReviewPolicy.due(later, today: 200, build: 4))
    }

    func testSecondPromptNeedsNinetyDaysAndThirtyOpeningDays() {
        let r = ReviewPolicy.asked(opened(Array(0..<10)), build: 1, today: 10)
        let thirty = opened(Array(11..<41), from: r)
        XCTAssertEqual(thirty.openingDays, 30)
        XCTAssertFalse(ReviewPolicy.due(thirty, today: 99, build: 2))
        XCTAssertTrue(ReviewPolicy.due(thirty, today: 100, build: 2))
        XCTAssertFalse(ReviewPolicy.due(opened(Array(11..<40), from: r), today: 200, build: 2))
    }

    func testLaterPromptsWaitAYear() {
        var r = ReviewPolicy.asked(opened(Array(0..<10)), build: 1, today: 10)
        r = ReviewPolicy.asked(opened(Array(11..<41), from: r), build: 2, today: 100)
        XCTAssertEqual(r.prompts, 2)
        let thirty = opened(Array(101..<131), from: r)
        XCTAssertFalse(ReviewPolicy.due(thirty, today: 464, build: 3))
        XCTAssertTrue(ReviewPolicy.due(thirty, today: 465, build: 3))
    }

    func testTheCountStopsGrowingAtTheThreshold() {
        XCTAssertEqual(opened(Array(0..<50)).openingDays, 10)
    }

    /// The thresholds Dahlia and Weatherfold shipped with; a change here changes every app.
    func testTheThresholdsOfEveryApp() {
        XCTAssertEqual(ReviewPolicy.minDays, 7)
        XCTAssertEqual(ReviewPolicy.minOpeningDays, 10)
        XCTAssertEqual(ReviewPolicy.secondDays, 90)
        XCTAssertEqual(ReviewPolicy.laterDays, 365)
        XCTAssertEqual(ReviewPolicy.againOpeningDays, 30)
    }

    // MARK: - Stored format

    /// A record saved by an app's earlier copy (JSON in its defaults) decodes unchanged, and back.
    func testARecordFromAnAppsEarlierCopyDecodes() throws {
        let stored = #"{"firstDay":20000,"days":[20000,20003],"askedDay":20010,"prompts":1,"askedBuild":528}"#
        let r = try JSONDecoder().decode(ReviewRecord.self, from: Data(stored.utf8))
        XCTAssertEqual(r, ReviewRecord(firstDay: 20000, days: [20000, 20003], askedDay: 20010, prompts: 1, askedBuild: 528))
        let again = try JSONDecoder().decode(ReviewRecord.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(again, r)
    }

    func testAFreshRecordDecodesFromItsOwnEncoding() throws {
        let stored = #"{"days":[],"prompts":0}"#
        XCTAssertEqual(try JSONDecoder().decode(ReviewRecord.self, from: Data(stored.utf8)), ReviewRecord())
    }

    // MARK: - Calendar day

    func testTheDayCountsFrom1970() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(ReviewPolicy.day(of: Date(timeIntervalSince1970: 0), calendar: utc), 0)
        XCTAssertEqual(ReviewPolicy.day(of: Date(timeIntervalSince1970: 86_400 * 20_000 + 3_600), calendar: utc), 20_000)
    }

    /// The local date counts, not UTC: late evening in New York and early morning in Tokyo are their own local days.
    func testTheDayIsTheLocalCalendarDay() {
        // 4 December 2026, 23:30 UTC.
        let instant = Date(timeIntervalSince1970: 1_796_427_000)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        var newYork = utc
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        var tokyo = utc
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!

        let day = ReviewPolicy.day(of: instant, calendar: utc)
        XCTAssertEqual(ReviewPolicy.day(of: instant, calendar: newYork), day, "18:30 on the same date")
        XCTAssertEqual(ReviewPolicy.day(of: instant, calendar: tokyo), day + 1, "08:30 on the next date")
    }
}
