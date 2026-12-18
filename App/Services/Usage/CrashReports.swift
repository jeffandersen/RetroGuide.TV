#if os(iOS)
import MetricKit
import RetroGuideKit

/// Usage events carry only the existing build and day. A separate, local
/// summary is available to share from Help when MetricKit reports a crash.
final class CrashReports: NSObject, MXMetricManagerSubscriber, Sendable {
    static let shared = CrashReports()

    private enum Key {
        static let history = "diagnostics.playback"
        static let reports = "diagnostics.localReports"
    }

    private struct Summary: Sendable {
        let start: Date
        let end: Date
        let build: String
        let description: String
    }

    @MainActor private var registered = false
    @MainActor private var current = PlaybackDiagnostics(build: AppIdentity.build)
    @MainActor private lazy var previous: PlaybackDiagnostics? = {
        guard let data = UserDefaults.standard.data(forKey: Key.history) else { return nil }
        return try? JSONDecoder().decode(PlaybackDiagnostics.self, from: data)
    }()

    @MainActor func start() {
        guard !registered else { return }
        registered = true
        _ = previous
        MXMetricManager.shared.add(self)
    }

    @MainActor func note(_ state: PlaybackDiagnostics.State, player: PlaybackDiagnostics.Player) {
        _ = previous
        guard current.record(state, player: player),
              let data = try? JSONEncoder().encode(current) else { return }
        UserDefaults.standard.set(data, forKey: Key.history)
    }

    @MainActor var shareText: String? {
        guard let reports = UserDefaults.standard.stringArray(forKey: Key.reports),
              !reports.isEmpty else { return nil }
        return PlaybackDiagnostics.retained(reports).joined(separator: "\n\n")
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let events = payloads.flatMap(Self.events(in:))
        guard !events.isEmpty else { return }
        let summaries = payloads.flatMap(Self.summaries(in:))
        Task { @MainActor in
            for event in events { PurchaseAttribution.shared.record(event) }
            self.save(summaries)
        }
    }

    private static func summaries(in payload: MXDiagnosticPayload) -> [Summary] {
        (payload.crashDiagnostics ?? []).map { crash in
            let build = PlaybackDiagnostics.safeBuild(crash.metaData.applicationBuildVersion)
            let reason = PlaybackDiagnostics.termination(crash.terminationReason)
            let signature = AppStackFingerprint.make(
                from: crash.callStackTree.jsonRepresentation(),
                executable: Bundle.main.executableURL?.lastPathComponent ?? "RetroGuide"
            ) ?? "unavailable"
            let signal = crash.signal?.stringValue ?? "unknown"
            let exception = crash.exceptionType?.stringValue ?? "unknown"
            let text = """
            RetroGuide.TV · build \(build)
            Termination \(reason) · signal \(signal) · exception \(exception)
            App stack fingerprint \(signature)
            """
            return Summary(start: payload.timeStampBegin, end: payload.timeStampEnd,
                           build: build, description: text)
        }
    }

    @MainActor private func save(_ summaries: [Summary]) {
        guard !summaries.isEmpty else { return }
        var reports = UserDefaults.standard.stringArray(forKey: Key.reports) ?? []
        for summary in summaries {
            var text = summary.description
            if let context = previous?.context(for: summary.build, from: summary.start, through: summary.end) {
                text += "\nPrevious session in reporting window (timing approximate)\n" + context
            }
            reports.append(text)
        }
        UserDefaults.standard.set(PlaybackDiagnostics.retained(reports), forKey: Key.reports)
    }

    private static func events(in payload: MXDiagnosticPayload) -> [UsageEvent] {
        let crashes = (payload.crashDiagnostics ?? []).map {
            UsageEvent(.crashed, detail: $0.metaData.applicationBuildVersion, on: payload.timeStampEnd)
        }
        let hangs = (payload.hangDiagnostics ?? []).map {
            UsageEvent(.hung, detail: $0.metaData.applicationBuildVersion, on: payload.timeStampEnd)
        }
        return crashes + hangs
    }
}
#endif
