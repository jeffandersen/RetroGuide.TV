import Foundation

/// Limit requests across view appearances and respect CloudKit backoff.
public struct ChannelOrderRefresh: Sendable {
    private static let active: Duration = .seconds(6)
    private static let idleLimit: Duration = .seconds(30)
    private static let failureLimit: Duration = .seconds(120)
    private var interval = active
    private var nextCheck: ContinuousClock.Instant?
    private var nextOpening: ContinuousClock.Instant?

    public init() {}

    public func remaining(at now: ContinuousClock.Instant) -> Duration {
        guard let nextCheck else { return .zero }
        return max(.zero, now.duration(to: nextCheck))
    }

    /// Reserve the opening check while the initial setup is being published.
    public mutating func initialFetchCompleted(at now: ContinuousClock.Instant) {
        _ = begin(at: now, opening: true)
    }

    /// Opening Channels can shorten an idle interval, never a failure backoff.
    public mutating func begin(at now: ContinuousClock.Instant, opening: Bool = false) -> Bool {
        if let earliest = opening ? nextOpening : nextCheck, now < earliest { return false }
        if opening { interval = Self.active }
        nextCheck = now.advanced(by: Self.active)
        nextOpening = nextCheck
        return true
    }

    public mutating func receivedChange(at now: ContinuousClock.Instant) {
        interval = Self.active
        nextCheck = now.advanced(by: interval)
    }

    public mutating func unchanged(at now: ContinuousClock.Instant) {
        interval = min(Self.idleLimit, interval * 2)
        nextCheck = now.advanced(by: interval)
    }

    public mutating func failed(at now: ContinuousClock.Instant, retryAfter: TimeInterval?) {
        interval = min(Self.failureLimit, interval * 2)
        let pause = max(interval, .seconds(retryAfter ?? 0))
        nextCheck = max(nextCheck ?? now, now.advanced(by: pause))
        nextOpening = nextCheck
    }
}
