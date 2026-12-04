import Foundation

// The one rating rule of every tearoom.one app (tearoom-android-kit ADR-0006, user decisions of 11 and 12 November
// 2026), as the Android kit's `ReviewPolicy.kt` has it. Moved from Dahlia's `ReviewPolicy` (ADR-0005). Pure: the app
// reads the clock, keeps the record where it likes and asks StoreKit; the kit only says when.

/// What is remembered about the openings. Days are local calendar days as numbers (see `ReviewPolicy.day(of:calendar:)`),
/// so time zones and clock changes count by the calendar, not by 24-hour spans.
///
/// The property names are the stored keys of Dahlia's and Weatherfold's earlier copies, so a record an app saved
/// before it switched to the kit decodes unchanged.
public struct ReviewRecord: Equatable, Codable, Sendable {
    /// The day of the first counted opening.
    public var firstDay: Int?
    /// The different days the app came to the foreground in the current round; a day seen again does not count twice.
    public var days: Set<Int>
    /// The day of the last real prompt; starts the longer wait.
    public var askedDay: Int?
    /// How many real prompts went to the system; decides how long the next one waits.
    public var prompts: Int
    /// The build number the prompt was last asked for; at most once per build.
    public var askedBuild: Int?

    public init(firstDay: Int? = nil, days: Set<Int> = [], askedDay: Int? = nil, prompts: Int = 0, askedBuild: Int? = nil) {
        self.firstDay = firstDay
        self.days = days
        self.askedDay = askedDay
        self.prompts = prompts
        self.askedBuild = askedBuild
    }

    /// The opening days counted in the current round.
    public var openingDays: Int { days.count }
}

/// When to ask for a rating: the first time once the app was opened on 10 different days over at least 7, then after
/// 90 days and 30 more opening days, later after a year and 30 opening days; never twice for the same build.
public enum ReviewPolicy {
    /// Days to wait before the first prompt, counted from the first opening.
    public static let minDays = 7
    /// Opening days before the first prompt.
    public static let minOpeningDays = 10
    /// Days to wait after the first prompt.
    public static let secondDays = 90
    /// Days to wait after every later prompt.
    public static let laterDays = 365
    /// Opening days before every prompt after the first.
    public static let againOpeningDays = 30

    /// The days to wait in the current round: since the first opening, or since the last prompt.
    public static func daysNeeded(_ r: ReviewRecord) -> Int {
        switch r.prompts {
        case 0: minDays
        case 1: secondDays
        default: laterDays
        }
    }

    /// The opening days to count in the current round.
    public static func openingDaysNeeded(_ r: ReviewRecord) -> Int { r.prompts == 0 ? minOpeningDays : againOpeningDays }

    /// The days since the start of the current round on `today`.
    public static func daysWaited(_ r: ReviewRecord, today: Int) -> Int {
        (r.askedDay ?? r.firstDay).map { today - $0 } ?? 0
    }

    /// The app came to the foreground on `today`; counts each day once.
    public static func opened(_ r: ReviewRecord, today: Int) -> ReviewRecord {
        var next = r
        if r.firstDay == nil {
            next.firstDay = today
            next.days = [today]
        } else if !r.days.contains(today) && r.openingDays < openingDaysNeeded(r) {
            // Enough days counted: the set stops growing, the rule only asks for the threshold.
            next.days.insert(today)
        }
        return next
    }

    /// The rule is met for `build` on `today`.
    public static func due(_ r: ReviewRecord, today: Int, build: Int) -> Bool {
        guard r.firstDay != nil else { return false }
        return daysWaited(r, today: today) >= daysNeeded(r) && r.openingDays >= openingDaysNeeded(r) && r.askedBuild != build
    }

    /// The prompt went to the system for `build` on `today`: starts the longer wait and a new count.
    public static func asked(_ r: ReviewRecord, build: Int, today: Int) -> ReviewRecord {
        var next = r
        next.askedBuild = build
        next.askedDay = today
        next.prompts += 1
        next.days = []
        return next
    }

    /// The local calendar day of `date` as a number: the local year, month and day counted as days since 1970 in a
    /// fixed UTC calendar, so a change of time zone never shifts it (the Android kit's `LocalDate.toEpochDay`).
    public static func day(of date: Date = Date(), calendar: Calendar = .current) -> Int {
        let local = calendar.dateComponents([.year, .month, .day], from: date)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        guard let day = utc.date(from: local) else { return 0 }
        return Int((day.timeIntervalSince1970 / 86_400).rounded(.down))
    }
}
