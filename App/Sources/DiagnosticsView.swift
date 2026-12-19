import SwiftUI
import CallKit

struct DiagnosticsView: View {
    @Environment(AppModel.self) private var model
    @State private var reloading = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                DiagCard(title: "Spam call blocking",
                         detail: callDetail,
                         ok: model.callProtectionActive,
                         actionTitle: model.callDirStatus == .enabled ? nil : "Open Settings",
                         action: { model.openCallSettings() })

                DiagCard(title: "In-app text filter",
                         detail: smsDetail,
                         ok: model.isPro && model.data.settings.smsFilterEnabled,
                         actionTitle: nil, action: nil)

                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("How SMS filtering is verified")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.textPrimary)
                        Text("iOS doesn’t share filter status or message counts with Nixring. Select Nixring in the Messages filtering settings. The filter only handles SMS and MMS from unknown senders. It doesn’t filter iMessage.")
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                }

                Text("After an update or renewal, reopen Nixring to verify Pro. SMS filtering can pause until verification. Call rules change when iOS reloads the list.")
                    .font(.footnote).foregroundStyle(Palette.textSecondary)

                PrimaryButton(title: reloading ? String(localized: "Reloading…") : String(localized: "Reload protection"), systemImage: "arrow.clockwise") {
                    Task {
                        reloading = true
                        await model.reloadDirectory()
                        reloading = false
                    }
                }
            }
            .padding(20)
        }
        .nixringBackground()
        .navigationTitle("Protection status")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.refreshStatus() }
    }

    private var callDetail: LocalizedStringKey {
        switch model.callDirStatus {
        case .enabled:
            if model.reloadFailed { return "iOS couldn’t load your latest rules. Try reloading below." }
            if model.isReloading { return "Updating your rules…" }
            if !model.data.settings.protectionEnabled { return "Enabled in Settings, but paused in the app." }
            if !model.hasRules { return "Enabled. Add a number or range to start blocking." }
            return "Your rules are enabled. Use Check a number on Shield to test a specific caller."
        case .disabled:
            return "Turned off in Settings. Tap below to enable Nixring."
        case .unknown:
            return "Status unknown. Open Settings to enable Nixring."
        @unknown default:
            return "Unknown status."
        }
    }

    private var smsDetail: LocalizedStringKey {
        if !model.isPro { return "Junk text filtering is a Pro feature." }
        return model.data.settings.smsFilterEnabled
            ? "Enabled here. Check that Nixring is also selected as your message filter in iOS."
            : "Turned off in the app."
    }
}

private struct DiagCard: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let ok: Bool
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(ok ? Palette.success : Palette.amber)
                    Text(title).font(.headline).foregroundStyle(Palette.textPrimary)
                    Spacer()
                }
                Text(detail).font(.subheadline).foregroundStyle(Palette.textSecondary)
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.accent).padding(.top, 2)
                }
            }
        }
    }
}
