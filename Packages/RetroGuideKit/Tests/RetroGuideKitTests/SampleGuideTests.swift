import Foundation
import Testing
@testable import RetroGuideKit

@Suite("Guide preview")
struct SampleGuideTests {
    @Test func previewHasContinuousDistinctProgramsWithoutPlaybackSources() throws {
        let channels = SampleGuide.channels(movies: "Movies", shows: "Shows")
        let slot = ScheduleGrid.halfHour.interval
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let window = DateInterval(start: start, duration: slot * 3)
        #expect(channels.count == 4)
        #expect(Set(channels.map(\.id)).count == channels.count)
        var ids: Set<String> = []
        for channel in channels {
            let programs = channel.timeline.programs(overlapping: window)
            #expect(programs.count == 3)
            for (index, program) in programs.enumerated() {
                #expect(ids.insert(program.id).inserted)
                #expect(program.start == start.addingTimeInterval(slot * Double(index)))
                #expect(program.item.versions.isEmpty)
                let next = try #require(channel.timeline.program(after: program))
                #expect(next.start == program.slotEnd)
                #expect(next.item.title != program.item.title)
            }
        }
    }
}
