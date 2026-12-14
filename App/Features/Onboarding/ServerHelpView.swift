import RetroGuideKit
import SwiftUI

/// A viewer can explore the guide or learn how to get a server without
/// leaving the current setup step, even after linking a Plex account.
struct ServerHelpButtons: View {
    @State private var showsHelp = false
    @State private var showsGuide = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignTokens.Spacing.md) { actions.fixedSize(horizontal: true, vertical: false) }
            VStack(spacing: DesignTokens.Spacing.sm) { actions }
        }
        .buttonStyle(.retro)
        .appSheet(isPresented: $showsHelp) {
            ServerHelpView(showsGuide: $showsGuide)
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Preview Guide", systemImage: "rectangle.grid.3x2") { open(guide: true) }
            .accessibilityIdentifier("preview-guide")
        Button("I don’t have a server") { open(guide: false) }
            .accessibilityIdentifier("no-server-help")
    }

    private func open(guide: Bool) {
        showsGuide = guide
        showsHelp = true
    }
}

private struct ServerHelpView: View {
    private enum Layout {
        static let width = PlatformMetric.value(tv: CGFloat(1_400), touch: 760)
    }

    @Binding var showsGuide: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                HStack(spacing: DesignTokens.Spacing.md) {
                    Text(showsGuide ? String(localized: "Sample guide") : String(localized: "Add a Plex or Jellyfin server"))
                        .font(Typography.title)
                        .foregroundStyle(theme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: .zero)
                    Button("Done") { dismiss() }
                        .buttonStyle(.retro)
                        .fixedSize()
                }
                if showsGuide {
                    SampleGuideView()
                    Text("Needs a Plex or Jellyfin server, yours or one shared with you. No videos are included.")
                        .secondaryText()
                    Button("I don’t have a server") { showsGuide = false }
                        .accessibilityIdentifier("sample-no-server-help")
                        .buttonStyle(.retro)
                } else {
                    instructions
                    Button("Preview Guide", systemImage: "rectangle.grid.3x2") { showsGuide = true }
                        .accessibilityIdentifier("help-preview-guide")
                        .buttonStyle(.retroPrimary)
                }
            }
            .frame(maxWidth: Layout.width, alignment: .leading)
            .padding(DesignTokens.Spacing.lg)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .onChange(of: showsGuide, initial: true) {
            let step: UsageEvent.SetupStep = showsGuide ? .guidePreview : .noServerHelp
            PurchaseAttribution.shared.record(UsageEvent(.setup, detail: step.rawValue))
        }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            Label("Install Plex Media Server or Jellyfin on the computer with your videos, add your folders, then connect here.", systemImage: "desktopcomputer")
            Divider()
            Label("Or ask a server owner for a Plex invitation or a Jellyfin address and login.", systemImage: "person.2")
        }
        .font(Typography.body)
        .foregroundStyle(theme.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
        .panel(padding: DesignTokens.Spacing.lg)
    }
}
