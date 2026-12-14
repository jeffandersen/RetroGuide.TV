import Foundation
import Testing
@testable import RetroGuideKit

@Suite("Usage ledger")
struct UsageLedgerTests {
    @Test("Repeated visits to the guide send each deferral reason at most once per day")
    func ratingDeferrals() async {
        let ledger = UsageLedger(file: file())
        let now = Date.now
        for reason in RatingPromptPacing.Deferral.allCases {
            let event = UsageEvent(.ratingDeferred, detail: reason.rawValue, on: now)
            #expect(await ledger.record(event))
            #expect(await !ledger.record(event))
        }
        #expect(await ledger.pendingCount == RatingPromptPacing.Deferral.allCases.count)
    }

    private func file() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("usage.json")
    }

    @Test("A batch the service refuses is dropped; one it can't reach is kept")
    func refusedAndOffline() async {
        let ledger = UsageLedger(file: file())
        await ledger.record(UsageEvent(.setup, detail: "welcome"))
        #expect(await ledger.drain { _ in throw URLError(.notConnectedToInternet) } == false)
        #expect(await ledger.pendingCount == 1)
        #expect(await ledger.drain { _ in throw UsageLedger.Rejected() })
        #expect(await ledger.pendingCount == 0)
    }

    @Test("When the queue is full, daily marks make room before first-day steps")
    func fullQueueKeepsSetupSteps() async {
        let ledger = UsageLedger(file: file())
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        await ledger.record(UsageEvent(.setup, detail: "welcome", on: start))
        for day in 1...UsageLedger.Limits.pending {
            await ledger.record(UsageEvent(.active, detail: "plex", on: start.addingTimeInterval(Double(day) * 86_400)))
        }
        let sent = Sent()
        await ledger.drain { batch in await sent.add(batch) }
        #expect(await sent.events.count == UsageLedger.Limits.pending)
        #expect(await sent.events.first == UsageEvent(.setup, detail: "welcome", on: start))
    }

    private actor Sent {
        var events: [UsageEvent] = []
        func add(_ batch: [UsageEvent]) { events += batch }
    }
}

@Suite("Watch time tally")
struct WatchTimeTallyTests {
    @Test("Each threshold is reported once a day, and a new day starts over")
    func thresholdsOncePerDay() {
        var tally = WatchTimeTally()
        let morning = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(tally.add(10 * 60, at: morning).isEmpty)
        #expect(tally.add(55 * 60, at: morning) == [.quarterHour, .hour])
        #expect(tally.add(60 * 60, at: morning).isEmpty)
        #expect(tally.add(20 * 60, at: morning.addingTimeInterval(86_400)) == [.quarterHour])
    }
}

@Suite("Usage days")
struct UsageDayTests {
    /// The dashboard counts installs by US Central days; usage marks must start
    /// their day at that same midnight, not at UTC midnight (6 PM Central).
    @Test("A day runs from midnight to midnight Central, in winter and summer")
    func centralMidnight() throws {
        let utc = TimeZone(identifier: "UTC")!
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) throws -> Date {
            try #require(DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: utc, year: y, month: m, day: d, hour: h, minute: min).date)
        }
        // Dec 5, 6:30 PM CST is after UTC midnight but still Dec 5 here.
        #expect(UsageEvent(.active, on: try at(2026, 12, 6, 0, 30)).day == "2026-12-05")
        // 11:59 PM and 12:01 AM CST fall on different days.
        #expect(UsageEvent(.active, on: try at(2026, 12, 6, 5, 59)).day == "2026-12-05")
        #expect(UsageEvent(.active, on: try at(2026, 12, 6, 6, 1)).day == "2026-12-06")
        // Daylight saving: midnight CDT is 5 AM UTC.
        #expect(UsageEvent(.active, on: try at(2026, 7, 4, 4, 59)).day == "2026-07-03")
        #expect(UsageEvent(.active, on: try at(2026, 7, 4, 5, 1)).day == "2026-07-04")
    }
}
