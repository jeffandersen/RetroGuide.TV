import RetroGuideKit
import SwiftUI

struct ServerPickerStepView: View {
    private enum Copy {
        static let allAdded = String(localized: "Every Plex server on this account is already added.")
    }

    private enum Layout {
        static let listWidth = PlatformMetric.value(tv: CGFloat(1_000), touch: 600)
    }

    let servers: [PlexServerCandidate]
    /// False when the account has no server, neither its own nor shared with it.
    let accountHasServers: Bool
    let onSharedLibrary: ((ServerKind) -> Void)?
    let onChoose: (PlexServerCandidate) -> Void
    let onSearchAgain: () -> Void
    let onAnotherAccount: () -> Void
    let onJellyfin: () -> Void
    let onCancel: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        if accountHasServers {
            serverList
        } else {
            noServers
        }
    }

    private var noServers: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            Text("No Plex servers found")
                .font(Typography.title)
                .foregroundStyle(theme.textPrimary)
            Label("Accept any pending Plex invitation in your email, then search again.", systemImage: "envelope")
                .font(Typography.body)
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Search Again", systemImage: "arrow.clockwise", action: onSearchAgain)
                .buttonStyle(.retroPrimary)
            Divider()
            Label("Sign in with the Plex account that has your server, or the one a friend shared their server with.", systemImage: "person.crop.circle")
                .font(Typography.body)
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Use Another Plex Account", action: onAnotherAccount)
                .buttonStyle(.retro)
            alternateActions
            if let onSharedLibrary {
                ServerHelpButtons(onSharedLibrary: onSharedLibrary)
            }
        }
        .columnWidth(Layout.listWidth, alignment: .leading)
        .panel(padding: DesignTokens.Spacing.lg)
    }

    private var serverList: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            Text("Choose a server")
                .font(Typography.title)
                .foregroundStyle(theme.textPrimary)
            ScrollView {
                VStack(spacing: DesignTokens.Spacing.sm) {
                    if servers.isEmpty {
                        Text(Copy.allAdded)
                            .secondaryText()
                    }
                    ForEach(servers) { server in
                        Button {
                            onChoose(server)
                        } label: {
                            HStack {
                                Image(systemName: "server.rack")
                                Text(server.name)
                                Spacer()
                                Text(server.isOwned ? "Your server" : "Shared with you")
                                    .secondaryText()
                            }
                        }
                        .buttonStyle(.retroRow)
                    }
                }
                .padding(DesignTokens.Spacing.md)
            }
            alternateActions
        }
        .columnWidth(Layout.listWidth)
    }

    private var alternateActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignTokens.Spacing.md) { alternatives }
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) { alternatives }
        }
    }

    @ViewBuilder
    private var alternatives: some View {
        Button("Connect Jellyfin", action: onJellyfin)
            .buttonStyle(.retro)
        Button("Cancel", action: onCancel)
            .buttonStyle(.retro)
    }
}
