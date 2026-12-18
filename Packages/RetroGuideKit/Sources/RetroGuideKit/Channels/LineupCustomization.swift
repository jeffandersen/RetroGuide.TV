import Foundation

/// The user's edits on top of the automatic lineup. Persisted by the app.
public struct LineupCustomization: Codable, Sendable, Hashable {
    public var hiddenChannelIDs: Set<String>
    public var orderingOverrides: [String: ScheduleOrdering]
    /// Schedule order for every automatic channel without its own override
    /// (`nil`: each channel keeps its built-in order). Never Release Order,
    /// which is chosen channel by channel (see ``ScheduleOrdering/forAllChannels``).
    public var defaultOrdering: ScheduleOrdering? {
        didSet { defaultOrdering = defaultOrdering.map(ScheduleOrdering.forAllChannels) }
    }
    /// How many channels may air the same show at the same time.
    public var simulcastLimit: SimulcastLimit
    public var customChannels: [ChannelDefinition]
    /// Preferred display order by channel ID. Nil keeps legacy channel numbers.
    public var customChannelOrder: [String]?
    /// Automatic channel groups the user turned off (custom channels are never disabled).
    public var disabledSources: Set<ChannelSource>
    /// Shows and movies removed from a channel by hand, by channel id: the show's
    /// (or movie's) id, ``MediaItem/showID``.
    public var removedTitles: [String: Set<String>]

    public init(
        hiddenChannelIDs: Set<String> = [],
        orderingOverrides: [String: ScheduleOrdering] = [:],
        defaultOrdering: ScheduleOrdering? = nil,
        simulcastLimit: SimulcastLimit = .two,
        customChannels: [ChannelDefinition] = [],
        customChannelOrder: [String]? = nil,
        disabledSources: Set<ChannelSource> = [],
        removedTitles: [String: Set<String>] = [:]
    ) {
        self.hiddenChannelIDs = hiddenChannelIDs
        self.orderingOverrides = orderingOverrides
        self.defaultOrdering = defaultOrdering.map(ScheduleOrdering.forAllChannels)
        self.simulcastLimit = simulcastLimit
        self.customChannels = customChannels
        self.customChannelOrder = customChannelOrder
        self.disabledSources = disabledSources
        self.removedTitles = removedTitles
    }

    /// Tolerant decoding so settings saved by older versions keep working.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hiddenChannelIDs = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenChannelIDs) ?? []
        // Orders from a newer version are skipped rather than losing every setting.
        orderingOverrides = (try container.decodeIfPresent([String: String].self, forKey: .orderingOverrides) ?? [:])
            .compactMapValues(ScheduleOrdering.init(rawValue:))
        defaultOrdering = (try? container.decodeIfPresent(String.self, forKey: .defaultOrdering)).flatMap { $0 }
            .flatMap(ScheduleOrdering.init(rawValue:)).map(ScheduleOrdering.forAllChannels)
        simulcastLimit = try container.decodeIfPresent(SimulcastLimit.self, forKey: .simulcastLimit) ?? .two
        customChannels = try container.decodeIfPresent([ChannelDefinition].self, forKey: .customChannels) ?? []
        customChannelOrder = try container.decodeIfPresent([String].self, forKey: .customChannelOrder)
        disabledSources = try container.decodeIfPresent(Set<ChannelSource>.self, forKey: .disabledSources) ?? []
        removedTitles = try container.decodeIfPresent([String: Set<String>].self, forKey: .removedTitles) ?? [:]
    }

    /// Resolves a saved or draft order against all current definitions. Channels
    /// added elsewhere follow the listed channels in their legacy number order.
    public func orderedCustomChannels(preferredOrder: [String]?) -> [ChannelDefinition] {
        let legacy = customChannels.sorted { ($0.number, $0.id) < ($1.number, $1.id) }
        guard let preferredOrder else { return legacy }
        var remaining = Dictionary(legacy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = preferredOrder.compactMap { remaining.removeValue(forKey: $0) }
        return ordered + legacy.compactMap { remaining.removeValue(forKey: $0.id) }
    }

    /// Projects guide numbers before resolving media so devices with different
    /// libraries still agree on a channel's number.
    public var numberedCustomChannels: [ChannelDefinition] {
        let ordered = orderedCustomChannels(preferredOrder: customChannelOrder)
        guard customChannelOrder != nil else { return ordered }
        return ordered.enumerated().map { index, definition in
            var channel = definition
            channel.number = ChannelNumbering.custom.lowerBound + index
            return channel
        }
    }

    /// Puts every channel on `ordering` at once: automatic channels through
    /// ``defaultOrdering`` and custom channels directly. Per-channel choices are
    /// cleared so the change really applies everywhere. `nil` returns every
    /// automatic channel to its built-in order.
    public mutating func setOrderingForAllChannels(_ ordering: ScheduleOrdering?) {
        let ordering = ordering.map(ScheduleOrdering.forAllChannels)
        defaultOrdering = ordering
        orderingOverrides.removeAll()
        guard let ordering else { return }
        for index in customChannels.indices {
            customChannels[index].ordering = ordering
        }
    }

    /// The next free number in the custom range.
    public var nextCustomChannelNumber: Int {
        let used = Set(customChannels.map(\.number))
        return ChannelNumbering.custom.first { !used.contains($0) } ?? ChannelNumbering.custom.upperBound
    }

    public static func customChannelID() -> String {
        "custom.\(UUID().uuidString.lowercased())"
    }
}
