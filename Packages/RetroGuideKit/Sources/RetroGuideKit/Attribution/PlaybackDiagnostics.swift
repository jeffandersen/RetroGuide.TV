import CryptoKit
import Foundation

/// A small, local playback history. Only state changes are recorded.
public struct PlaybackDiagnostics: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case tuning, playing, intermission, noSignal, stalled, off, background, foreground
    }

    public enum Player: String, Codable, Sendable {
        case retroguide, apple
    }

    private struct Transition: Codable, Equatable, Sendable {
        let player: Player
        let state: State
        let time: Date
    }

    private enum Limits {
        static let transitions = 8
        static let reportCount = 5
        static let buildLength = 32
    }

    private let build: String
    private var history: [Transition] = []

    public init(build: String) {
        self.build = Self.safeBuild(build)
    }

    @discardableResult
    public mutating func record(_ state: State, player: Player, at time: Date = .now) -> Bool {
        guard history.last?.player != player || history.last?.state != state else { return false }
        history.append(Transition(player: player, state: state, time: time))
        history = Array(history.suffix(Limits.transitions))
        return true
    }

    /// MetricKit can deliver a crash from a different launch or even an earlier version.
    /// Playback state from a previous session is context, never an inferred crash location.
    public func context(for reportedBuild: String, from start: Date, through end: Date) -> String? {
        guard build != "unknown", build == reportedBuild, start <= end else { return nil }
        let relevant = history.filter { start <= $0.time && $0.time <= end }
        guard !relevant.isEmpty else { return nil }
        return relevant.map { $0.player.rawValue + "." + $0.state.rawValue }.joined(separator: " → ")
    }

    public static func safeBuild(_ build: String) -> String {
        guard !build.isEmpty, build.utf8.count <= Limits.buildLength,
              build.allSatisfy({ $0 == "." || ($0.isASCII && $0.isNumber) }) else { return "unknown" }
        return build
    }

    public static func termination(_ reason: String?) -> String {
        guard let reason else { return "unknown" }
        let value = reason.lowercased()
        if value.contains("0x8badf00d") || value.contains("watchdog") { return "watchdog" }
        if value.contains("0xdead10cc") { return "suspended-with-lock" }
        if value.contains("jetsam") || value.contains("memory pressure") { return "memory-pressure" }
        if value.contains("codesigning") { return "code-signing" }
        if value.contains("namespace signal") { return "signal" }
        return "other"
    }

    public static func retained(_ reports: [String]) -> [String] {
        Array(reports.suffix(Limits.reportCount))
    }
}

/// Group reports by the affected app's frames without persisting symbols, paths or addresses.
public enum AppStackFingerprint {
    private enum Limits {
        static let bytes = 2 * 1024 * 1024
        static let nodes = 256
        static let frames = 8
        static let digestBytes = 12
    }

    public static func make(from data: Data, executable: String) -> String? {
        guard data.count <= Limits.bytes,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let stacks = root["callStacks"] as? [[String: Any]],
              let stack = stacks.first(where: { $0["threadAttributed"] as? Bool == true }),
              let roots = stack["callStackRootFrames"] as? [[String: Any]] else { return nil }
        var nodes = Array(roots.prefix(Limits.nodes).reversed())
        var frames: [String] = []
        var remaining = Limits.nodes
        while remaining > 0, frames.count < Limits.frames, let frame = nodes.popLast() {
            remaining -= 1
            if frame["binaryName"] as? String == executable,
               let uuidText = frame["binaryUUID"] as? String,
               let uuid = UUID(uuidString: uuidText),
               let offset = frame["offsetIntoBinaryTextSegment"] as? Int, offset >= 0 {
                frames.append("\(uuid.uuidString)+\(offset)")
            }
            if let children = frame["subFrames"] as? [[String: Any]] {
                nodes.append(contentsOf: children.prefix(remaining).reversed())
            }
        }
        guard !frames.isEmpty else { return nil }
        let digest = SHA256.hash(data: Data(frames.joined(separator: "/").utf8))
        return digest.prefix(Limits.digestBytes).map { String(format: "%02x", $0) }.joined()
    }
}
