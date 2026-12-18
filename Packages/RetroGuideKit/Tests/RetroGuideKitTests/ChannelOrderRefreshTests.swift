import Foundation
import Testing
@testable import RetroGuideKit

@Suite("Channel order refresh")
struct ChannelOrderRefreshTests {
    @Test("The first setup fetch covers Channels until the first scheduled check")
    func initialFetch() {
        var schedule = ChannelOrderRefresh()
        let now = ContinuousClock.now
        schedule.initialFetchCompleted(at: now)
        let duplicate = schedule.begin(at: now.advanced(by: .milliseconds(100)), opening: true)
        #expect(!duplicate)
        #expect(schedule.remaining(at: now) == .seconds(6))
        let due = schedule.begin(at: now.advanced(by: .seconds(6)))
        #expect(due)
    }

    @Test("Reopening coalesces nearby checks and shortens idle intervals")
    func pacing() {
        var schedule = ChannelOrderRefresh()
        let now = ContinuousClock.now
        let first = schedule.begin(at: now, opening: true)
        let duplicate = schedule.begin(at: now, opening: true)
        #expect(first && !duplicate)
        #expect(schedule.remaining(at: now) == .seconds(6))
        let check = now.advanced(by: .seconds(6))
        let due = schedule.begin(at: check)
        #expect(due)
        schedule.unchanged(at: check)
        #expect(schedule.remaining(at: check) == .seconds(12))
        let reopened = check.advanced(by: .seconds(7))
        let open = schedule.begin(at: reopened, opening: true)
        #expect(open)
        #expect(schedule.remaining(at: reopened) == .seconds(6))
    }

    @Test("Checks back off and CloudKit retry delays survive reopening")
    func throttling() {
        var schedule = ChannelOrderRefresh()
        var now = ContinuousClock.now
        for seconds in [12, 24, 30, 30] {
            let due = schedule.begin(at: now)
            #expect(due)
            schedule.unchanged(at: now)
            #expect(schedule.remaining(at: now) == .seconds(seconds))
            now = now.advanced(by: .seconds(seconds))
        }
        schedule.receivedChange(at: now)
        #expect(schedule.remaining(at: now) == .seconds(6))
        schedule.failed(at: now, retryAfter: 180)
        let premature = schedule.begin(at: now.advanced(by: .seconds(179)), opening: true)
        #expect(!premature)
        #expect(schedule.remaining(at: now) == .seconds(180))
        let due = schedule.begin(at: now.advanced(by: .seconds(180)), opening: true)
        #expect(due)
    }

    @Test("An incoming order preserves a drag, and the next move uses the latest saved order")
    func remoteDuringEdit() throws {
        let definitions = ["a", "b", "c"].enumerated().map { index, id in
            ChannelDefinition(id: id, number: 501 + index, name: id, rule: ChannelRule(), source: .custom)
        }
        var shared = SharedSettings()
        shared.lineup = LineupCustomization(customChannels: definitions)
        var draft = CustomChannelOrderDraft()
        draft.move(from: "b", to: "a", in: shared.lineup)
        shared.lineup.customChannelOrder = ["c", "a", "b"]
        let encoded = try shared.encoded()
        #expect(try encoded.get([String].self, SharedSettings.channelOrderKey) == ["c", "a", "b"])
        let remote = try SharedSettings(values: encoded).lineup
        #expect(draft.preview(in: remote).map(\.id) == ["b", "a", "c"])
        #expect(draft.change(in: remote) == ["b", "a", "c"])
        #expect(CustomChannelOrderDraft().preview(in: remote).map(\.id) == ["c", "a", "b"])
        draft.move(from: "b", to: "a", in: remote)
        #expect(draft.preview(in: remote).map(\.id) == ["a", "b", "c"])
        #expect(draft.change(in: remote) == ["a", "b", "c"])
        draft.move(from: "c", to: "a", in: remote)
        #expect(draft.change(in: remote) == nil)
    }
}
