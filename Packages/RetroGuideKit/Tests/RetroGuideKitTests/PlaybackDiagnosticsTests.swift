import Foundation
import Testing
@testable import RetroGuideKit

@Suite("Local playback diagnostics")
struct PlaybackDiagnosticsTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func contextRequiresMatchingWindowAndBuild() throws {
        var trace = PlaybackDiagnostics(build: "20261211.1")
        let first = trace.record(.tuning, player: .retroguide, at: start)
        let duplicate = trace.record(.tuning, player: .retroguide, at: start)
        let stateChange = trace.record(.playing, player: .retroguide, at: start.addingTimeInterval(1))
        let playerChange = trace.record(.playing, player: .apple, at: start.addingTimeInterval(2))
        #expect(first && !duplicate && stateChange && playerChange)
        let data = try JSONEncoder().encode(trace)
        let decoded = try JSONDecoder().decode(PlaybackDiagnostics.self, from: data)
        let end = start.addingTimeInterval(1)
        #expect(decoded.context(for: "20261211.1", from: start, through: end) == "retroguide.tuning → retroguide.playing")
        #expect(decoded.context(for: "20261211.1", from: end, through: end) == "retroguide.playing")
        #expect(decoded.context(for: "20261212.1", from: start, through: end) == nil)
        #expect(decoded.context(for: "20261211.1", from: end, through: start) == nil)
        #expect(decoded.context(for: "20261211.1", from: start, through: start.addingTimeInterval(-1)) == nil)
        #expect(decoded.context(for: "20261211.1", from: start.addingTimeInterval(4), through: start.addingTimeInterval(5)) == nil)
    }

    @Test func historyAndReportsAreBounded() {
        var trace = PlaybackDiagnostics(build: "17")
        for i in 0..<27 {
            trace.record(i.isMultiple(of: 2) ? .stalled : .noSignal, player: .apple, at: start)
        }
        let parts = trace.context(for: "17", from: start, through: start)?.components(separatedBy: " → ")
        #expect(parts?.count == 8)
        #expect(parts?.first == "apple.noSignal")
        #expect(parts?.last == "apple.stalled")
        #expect(PlaybackDiagnostics.retained((0...9).map(String.init)) == ["5", "6", "7", "8", "9"])
    }

    @Test func reportValuesAreAllowlisted() {
        #expect(PlaybackDiagnostics.safeBuild("17.4") == "17.4")
        #expect(PlaybackDiagnostics.safeBuild("17.4\nprivate") == "unknown")
        #expect(PlaybackDiagnostics.safeBuild(String(repeating: "1", count: 90)) == "unknown")
        #expect(PlaybackDiagnostics.termination("0x8BADF00D /private/file") == "watchdog")
        #expect(PlaybackDiagnostics.termination("Jetsam report") == "memory-pressure")
        #expect(PlaybackDiagnostics.termination("secret") == "other")
    }

    @Test func onlyAttributedAppFramesAffectFingerprint() throws {
        func sample(_ address: Int, _ offset: Int, app: String = "RetroGuide", attributed: Bool = true) throws -> String? {
            let node: [String: Any] = [
                "binaryName": app, "binaryUUID": "8C6ED319-609A-498B-AC44-2E98BF90276F",
                "address": address, "offsetIntoBinaryTextSegment": offset, "symbol": "private"
            ]
            let stack: [String: Any] = [
                "threadAttributed": attributed,
                "callStackRootFrames": [["binaryName": "UIKit", "subFrames": [node]]]
            ]
            let data = try JSONSerialization.data(withJSONObject: ["callStacks": [stack]])
            return AppStackFingerprint.make(from: data, executable: "RetroGuide")
        }
        let first = try #require(try sample(12345, 5))
        #expect(first.count == 24)
        #expect(first.allSatisfy { $0.isHexDigit })
        #expect(try sample(94223, 5) == first)
        #expect(try sample(12345, 7) != first)
        #expect(try sample(12345, 5, app: "UIKit") == nil)
        #expect(try sample(12345, 5, attributed: false) == nil)
        #expect(try sample(12345, -1) == nil)
        #expect(AppStackFingerprint.make(from: Data("broken".utf8), executable: "RetroGuide") == nil)
        #expect(AppStackFingerprint.make(from: Data(count: 3_000_000), executable: "RetroGuide") == nil)
    }
}
