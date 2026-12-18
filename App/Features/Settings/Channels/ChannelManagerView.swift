import RetroGuideKit
import SwiftUI

/// Every channel in one list: find one, show only favorites or hidden ones,
/// and star or hide a channel from its row. A row opens the channel's page.
struct ChannelManagerView: View {
    private enum Filter: Hashable {
        case all, favorites, hidden
    }

    private struct OrderDraft {
        let session = UUID()
        let originalIDs: [String]
        var ids: [String]

        init(ids: [String]) {
            originalIDs = ids
            self.ids = ids
        }
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var query = ""
    @State private var filter = Filter.all
    @State private var orderDraft: OrderDraft?
    @State private var confirmsDiscard = false
    @FocusState private var orderFocus: ChannelOrderFocus?

    var body: some View {
        SettingsPage(title: String(localized: "Channels"), onExit: remoteExit) {
            channelBrowser
        }
        #if os(iOS)
        .navigationBarBackButtonHidden(orderDraft != nil)
        .toolbar {
            if orderDraft != nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancelOrder)
                }
            }
        }
        #endif
        .confirmationDialog("Discard order changes?", isPresented: $confirmsDiscard) {
            Button("Discard Changes", role: .destructive) { orderDraft = nil }
            Button("Keep Editing", role: .cancel) {}
        }
    }

    private var remoteExit: (() -> Void)? {
        #if os(tvOS)
        { if orderDraft == nil { dismiss() } else { cancelOrder() } }
        #else
        nil
        #endif
    }

    private var channelBrowser: some View {
        let channels = matching
        let canEditOrder = app.customization.customChannels.count > 1 && !app.parentalControls.needsAuthorization
        return Group {
            TextField("Find a channel", text: $query)
                .font(Typography.settingsBody)
                .padding(.horizontal, DesignTokens.Spacing.md)
                .frame(minHeight: DesignTokens.Control.minimumHeight)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.medium))
            filters
            ForEach(ChannelSource.allCases, id: \.self) { source in
                let group = channels.filter { $0.definition.source == source }
                let draft = source == .custom ? orderDraft : nil
                if !group.isEmpty || draft != nil || (source == .custom && canEditOrder) {
                    SettingsSection(source.displayName) {
                        if source == .custom && (canEditOrder || draft != nil) {
                            Button(draft == nil ? "Edit Order" : "Save Order") {
                                if let draft {
                                    if app.saveCustomChannelOrder(draft.ids) { orderDraft = nil }
                                } else {
                                    beginOrder()
                                }
                            }
                            .buttonStyle(RetroButtonStyle(
                                prominence: draft == nil ? .secondary : .primary,
                                scaleAnchor: .trailing
                            ))
                            .disabled(app.parentalControls.needsAuthorization)
                            #if os(tvOS)
                            .focused($orderFocus, equals: .button)
                            .onMoveCommand(perform: moveFromSaveOrder)
                            .onKeyPress(.downArrow) {
                                focusFirstOrderHandle() ? .handled : .ignored
                            }
                            #endif
                        }
                    } content: {
                        if let draft {
                            orderRows(draft)
                        } else {
                            LazyVStack(spacing: DesignTokens.Spacing.sm) {
                                ForEach(group) { channel in
                                    ChannelListRow(definition: channel.definition, channel: channel)
                                }
                            }
                        }
                    }
                }
            }
            if channels.isEmpty && orderDraft == nil {
                Text(query.isEmpty ? String(localized: "No channels here yet.") : String(localized: "No matching channels"))
                    .font(Typography.settingsBody)
                    .foregroundStyle(theme.textSecondary)
            }
        }
    }

    private func orderRows(_ draft: OrderDraft) -> some View {
        let definitions = app.customization.orderedCustomChannels(preferredOrder: draft.ids)
        let displayed = Dictionary(uniqueKeysWithValues: app.customization.numberedCustomChannels.map { ($0.id, $0) })
        let resolved = Dictionary(uniqueKeysWithValues: app.lineup.filter { $0.definition.source == .custom }.map { ($0.id, $0) })
        return Group {
            #if os(tvOS)
            Text("Press Select to pick up a channel, Up or Down to move it, and Select again to drop it.")
                .secondaryText()
            #else
            Text("Drag the handles to reorder channels.")
                .secondaryText()
            #endif
            LazyVStack(spacing: DesignTokens.Spacing.sm) {
                ForEach(Array(definitions.enumerated()), id: \.element.id) { index, definition in
                    let goToSaveOrder: (() -> Void)? = index == 0 ? { focusSaveOrder() } : nil
                    let actions = ChannelMoveActions(
                        session: draft.session,
                        focus: $orderFocus,
                        up: index > 0 ? { move(from: definition.id, to: definitions[index - 1].id) } : nil,
                        down: index + 1 < definitions.count ? { move(from: definition.id, to: definitions[index + 1].id) } : nil,
                        focusSaveOrder: goToSaveOrder,
                        drop: { id in
                            guard orderDraft?.session == draft.session else { return false }
                            return move(from: id, to: definition.id)
                        }
                    )
                    ChannelListRow(definition: displayed[definition.id] ?? definition, channel: resolved[definition.id], reorder: actions)
                }
            }
        }
    }

    private func beginOrder() {
        let customization = app.customization
        let definitions = customization.orderedCustomChannels(preferredOrder: customization.customChannelOrder)
        orderDraft = OrderDraft(ids: definitions.map(\.id))
    }

    private func focusSaveOrder() {
        orderFocus = .button
    }

    @discardableResult
    private func focusFirstOrderHandle() -> Bool {
        guard let orderDraft,
              let first = app.customization.orderedCustomChannels(preferredOrder: orderDraft.ids).first
        else { return false }
        orderFocus = .handle(first.id)
        return true
    }

    #if os(tvOS)
    private var moveFromSaveOrder: ((MoveCommandDirection) -> Void)? {
        guard orderDraft != nil else { return nil }
        return { direction in
            if direction == .down { focusFirstOrderHandle() }
        }
    }
    #endif

    private func cancelOrder() {
        guard let orderDraft else { return }
        if orderDraft.ids == orderDraft.originalIDs { self.orderDraft = nil }
        else { confirmsDiscard = true }
    }

    @discardableResult
    private func move(from source: String, to target: String) -> Bool {
        guard var draft = orderDraft, source != target else { return false }
        var ids = app.customization.orderedCustomChannels(preferredOrder: draft.ids).map(\.id)
        guard let start = ids.firstIndex(of: source), let end = ids.firstIndex(of: target) else { return false }
        ids.remove(at: start)
        ids.insert(source, at: end)
        draft.ids = ids
        #if os(tvOS)
        orderDraft = draft
        #else
        withAnimation(DesignTokens.Motion.quickEase) { orderDraft = draft }
        #endif
        return true
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignTokens.Spacing.sm) {
                chip(String(localized: "All \(app.lineup.count)"), .all)
                if app.pro.isPro {
                    chip(String(localized: "Favorites \(app.lineup.filter(app.viewing.isFavorite).count)"), .favorites)
                }
                chip(String(localized: "Hidden \(app.lineup.filter(\.isHidden).count)"), .hidden)
            }
        }
        .scrollClipDisabled()
    }

    private func chip(_ title: String, _ value: Filter) -> some View {
        Button(title) { filter = value }
            .buttonStyle(filter == value ? .retroPrimary : .retro)
    }

    private var matching: [Channel] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return app.lineup.filter { channel in
            switch filter {
            case .all: break
            case .favorites: guard app.viewing.isFavorite(channel) else { return false }
            case .hidden: guard channel.isHidden else { return false }
            }
            return search.isEmpty || channel.name.localizedCaseInsensitiveContains(search)
                || channel.callSign.localizedCaseInsensitiveContains(search) || String(channel.number) == search
        }
    }
}

/// A channel's row: number, name and size open its page; the star and the eye
/// favorite and hide it in place.
private struct ChannelListRow: View {
    let definition: ChannelDefinition
    let channel: Channel?
    var reorder: ChannelMoveActions?

    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @State private var showsUpgrade = false

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            channelBox
            Button {
                toggleFavorite()
            } label: {
                Label(isFavorite ? String(localized: "Remove favorite") : String(localized: "Add favorite"),
                      systemImage: isFavorite ? "star.fill" : "star")
                    .labelStyle(.iconOnly)
            }
            .channelRowIconStyle()
            Button {
                app.setHidden(!isHidden, channelID: definition.id)
            } label: {
                Label(isHidden ? String(localized: "Show in guide") : String(localized: "Hide from guide"),
                      systemImage: isHidden ? "eye.slash" : "eye")
                    .labelStyle(.iconOnly)
            }
            .channelRowIconStyle()
        }
        #if os(tvOS)
        .onMoveCommand(perform: moveToSaveOrder)
        .onKeyPress(.upArrow) {
            guard let focusSaveOrder = reorder?.focusSaveOrder else { return .ignored }
            focusSaveOrder()
            return .handled
        }
        #endif
        .appSheet(isPresented: $showsUpgrade) { ProUpgradeSheet(entry: .favorites) }
    }

    #if os(tvOS)
    private var moveToSaveOrder: ((MoveCommandDirection) -> Void)? {
        guard let focusSaveOrder = reorder?.focusSaveOrder else { return nil }
        return { direction in
            if direction == .up { focusSaveOrder() }
        }
    }
    #endif

    @ViewBuilder
    private var channelBox: some View {
        if let reorder {
            HStack(spacing: DesignTokens.Spacing.sm) {
                label
                    .padding(.leading, DesignTokens.Spacing.md)
                    .padding(.vertical, DesignTokens.Spacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ChannelOrderHandle(channelID: definition.id, name: definition.name, actions: reorder)
                    .padding(.trailing, DesignTokens.Spacing.xs)
            }
            .font(Typography.settingsBody)
            .frame(minHeight: DesignTokens.Control.minimumHeight)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.medium))
            .modifier(ChannelOrderDropTarget(actions: reorder))
        } else {
            NavigationLink {
                ChannelDetailView(channelID: definition.id)
            } label: {
                label
            }
        }
    }

    private var label: some View {
        ChannelRowLabel(definition: definition, channel: channel, isHidden: isHidden)
    }

    private var isHidden: Bool {
        if reorder != nil { return app.customization.hiddenChannelIDs.contains(definition.id) }
        return channel?.isHidden ?? false
    }

    private var isFavorite: Bool {
        channel.map(app.viewing.isFavorite) ?? app.viewing.favoriteIDs.contains(definition.id)
    }

    private func toggleFavorite() {
        guard app.pro.isPro else { showsUpgrade = true; return }
        if let channel { app.viewing.toggleFavorite(channel) }
        else if isFavorite { app.viewing.favoriteIDs.remove(definition.id) }
        else { app.viewing.favoriteIDs.insert(definition.id) }
    }
}

/// Channel number, name and size for list rows.
private struct ChannelRowLabel: View {
    let definition: ChannelDefinition
    let channel: Channel?
    let isHidden: Bool

    @Environment(\.rowIsFocused) private var rowIsFocused

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            Text(String(definition.number))
                .font(Typography.channelNumber)
                .frame(width: DesignTokens.Spacing.xxl, alignment: .trailing)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.hairline) {
                Text(definition.name)
                    .lineLimit(1)
                Text(detail)
                    .secondaryText()
                    .lineLimit(1)
            }
            Spacer(minLength: DesignTokens.Spacing.sm)
        }
        .opacity(isHidden && !rowIsFocused ? DesignTokens.Opacity.muted : 1)
    }

    private var detail: String {
        let size = channel.map { String(localized: "\($0.items.count) programs · \(ScheduleFormatting.hours($0.totalRuntime))") }
            ?? String(localized: "Unavailable on this device")
        return isHidden ? String(localized: "Hidden from guide") + " · " + size : size
    }
}

private enum ChannelOrderFocus: Hashable {
    case button
    case handle(String)
}

private struct ChannelMoveActions {
    let session: UUID
    let focus: FocusState<ChannelOrderFocus?>.Binding
    let up: (() -> Bool)?
    let down: (() -> Bool)?
    let focusSaveOrder: (() -> Void)?
    let drop: (String) -> Bool
}

private struct ChannelOrderHandle: View {
    let channelID: String
    let name: String
    let actions: ChannelMoveActions

    @Environment(\.theme) private var theme
    #if os(tvOS)
    @State private var isPickedUp = false
    @State private var isMoving = false

    private var isFocused: Bool { actions.focus.wrappedValue == .handle(channelID) }
    #endif

    var body: some View {
        control
            .accessibilityLabel(Text("Reorder \(name)"))
            .accessibilityActions {
                if let up = actions.up { Button("Move Up") { _ = up() } }
                if let down = actions.down { Button("Move Down") { _ = down() } }
            }
    }

    private var control: some View {
        #if os(tvOS)
        let handlesMove = isPickedUp || actions.focusSaveOrder != nil
        let moveAction: ((MoveCommandDirection) -> Void)? = handlesMove ? { move($0) } : nil
        let hint = isPickedUp ? Text("Press Select to drop.") : Text("Press Select to pick up.")
        return Button {
            isPickedUp.toggle()
        } label: {
            dots
                .opacity(isPickedUp ? 0 : 1)
                .overlay {
                    if isPickedUp {
                        Image(systemName: moveIndicator)
                            .font(Typography.callout)
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(isFocused ? theme.textOnFocus : theme.accent)
        }
        .channelRowIconStyle()
        .focused(actions.focus, equals: .handle(channelID))
        .onChange(of: isFocused) { _, focused in
            if !focused && !isMoving { isPickedUp = false }
        }
        .onMoveCommand(perform: moveAction)
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            guard isPickedUp || (press.key == .upArrow && actions.focusSaveOrder != nil) else { return .ignored }
            move(press.key == .upArrow ? .up : .down)
            return .handled
        }
        .accessibilityValue(isPickedUp ? Text("Picked up") : Text(""))
        .accessibilityHint(hint)
        #else
        dots
            .foregroundStyle(theme.accent)
            .frame(width: RetroIconButtonStyle.diameter, height: RetroIconButtonStyle.diameter)
            .background(theme.surfaceRaised, in: Circle())
            .contentShape(Circle())
            .draggable(ChannelOrderDrag(session: actions.session, channelID: channelID))
            .accessibilityElement(children: .ignore)
        #endif
    }

    private var dots: some View {
        VStack(spacing: DesignTokens.Spacing.xs) {
            ForEach(0..<3) { _ in
                HStack(spacing: DesignTokens.Spacing.xs) {
                    Circle().frame(width: DesignTokens.Spacing.xxs, height: DesignTokens.Spacing.xxs)
                    Circle().frame(width: DesignTokens.Spacing.xxs, height: DesignTokens.Spacing.xxs)
                }
            }
        }
    }

    #if os(tvOS)
    private var moveIndicator: String {
        if actions.up == nil { return "arrow.down" }
        if actions.down == nil { return "arrow.up" }
        return "arrow.up.and.down"
    }

    private func move(_ direction: MoveCommandDirection) {
        if direction == .up, let focusSaveOrder = actions.focusSaveOrder {
            focusSaveOrder()
            return
        }
        guard isPickedUp else { return }
        let action: (() -> Bool)?
        switch direction {
        case .up: action = actions.up
        case .down: action = actions.down
        default: return
        }
        guard let action else { return }
        isMoving = true
        withAnimation(DesignTokens.Motion.quickEase) {
            _ = action()
        } completion: {
            // tvOS can leave focus at the old row position as the list moves.
            actions.focus.wrappedValue = .handle(channelID)
            isMoving = false
        }
    }
    #endif
}

#if os(iOS)
private struct ChannelOrderDrag: Codable, Transferable {
    let session: UUID
    let channelID: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
            .visibility(.ownProcess)
    }
}
#endif

private struct ChannelOrderDropTarget: ViewModifier {
    let actions: ChannelMoveActions
    #if os(iOS)
    @Environment(\.theme) private var theme
    @State private var isTargeted = false
    #endif

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .overlay {
                if isTargeted {
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.medium)
                        .strokeBorder(theme.accent, lineWidth: DesignTokens.Stroke.focus)
                        .allowsHitTesting(false)
                }
            }
            .dropDestination(for: ChannelOrderDrag.self) { items, _ in
                guard let item = items.first, item.session == actions.session else { return false }
                return actions.drop(item.channelID)
            } isTargeted: { isTargeted = $0 }
        #else
        content
        #endif
    }
}

private extension View {
    /// Round icons on iPhone and iPad; focusable capsules on Apple TV.
    @ViewBuilder
    func channelRowIconStyle() -> some View {
        #if os(tvOS)
        buttonStyle(.retro)
        #else
        buttonStyle(.retroIcon)
        #endif
    }
}
