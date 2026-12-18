import Foundation

/// A reorder is local to the editor until Save. Resolve IDs against the live
/// lineup so edits to channel names and availability survive the operation.
public struct CustomChannelOrderDraft: Sendable {
    public let session = UUID()
    private var original: [String] = []
    private var moved: [String] = []

    public init() {}

    /// Nil means that saving should not write a new order or renumber anything.
    public func change(in lineup: LineupCustomization) -> [String]? {
        guard moved != original else { return nil }
        let proposed = lineup.orderedCustomChannels(preferredOrder: moved).map(\.id)
        guard proposed != lineup.orderedCustomChannels(preferredOrder: original).map(\.id),
              proposed != lineup.orderedCustomChannels(preferredOrder: lineup.customChannelOrder).map(\.id)
        else { return nil }
        return proposed
    }

    public func preview(in lineup: LineupCustomization) -> [ChannelDefinition] {
        var preview = lineup
        if let order = change(in: lineup) { preview.customChannelOrder = order }
        return preview.numberedCustomChannels
    }

    @discardableResult
    public mutating func move(from source: String, to target: String, in lineup: LineupCustomization) -> Bool {
        guard source != target else { return false }
        var ids = preview(in: lineup).map(\.id)
        guard let start = ids.firstIndex(of: source), let end = ids.firstIndex(of: target) else { return false }
        // A remote reorder may have arrived since the last drag. Keep the
        // preview, but compare this move with what is now saved on the device.
        original = lineup.orderedCustomChannels(preferredOrder: lineup.customChannelOrder).map(\.id)
        ids.remove(at: start)
        ids.insert(source, at: end)
        moved = ids
        return true
    }
}
