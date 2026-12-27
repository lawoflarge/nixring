import SwiftUI
import NixringCore
import StoreReviewSupport

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(AdsController.self) private var ads

    @Environment(\.scenePhase) private var phase
    @State private var checking = false
    @State private var completed = false
    @State private var diagnostics = false
    @State private var review = ReviewOpportunity(afterCompletions: 2)
    let isActive: Bool

    private var canRequestReview: Bool {
        isActive && phase == .active && !checking && !diagnostics && !model.showPaywall &&
            !model.isReloading && !model.reloadFailed && !model.hasStorageError &&
            !model.subs.busy && model.isProIfKnown != nil && ads.canChangePrivacy
    }

    private var summary: LocalizedStringKey {
        if model.isReloading { return "Updating" }
        if model.reloadFailed { return "Check setup" }
        if !model.data.settings.protectionEnabled { return "Paused" }
        if !model.hasRules { return "No rules" }
        return model.callProtectionActive ? "Rules on" : "Check setup"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    ShieldRing(active: model.callProtectionActive, summary: summary).padding(.top, 6)
                    PrimaryButton(title: String(localized: "Check a number"), systemImage: "magnifyingglass") {
                        completed = false
                        checking = true
                    }
                    statusBanner
                    HStack(spacing: 12) {
                        StatTile(title: "Exact blocks", value: "\(model.exactCount)", systemImage: "nosign")
                        StatTile(title: "Trusted numbers", value: "\(model.data.whitelist.count)",
                                 systemImage: "person.crop.circle.badge.checkmark", tint: Palette.accent2)
                    }
                    protectionCard
                    privacyCard
                    if !model.isPro { upgradeCard }
                }
                .padding(20)
            }
            .nixringBackground()
            // Under the cards, never over them. As an inset, so the last card
            // stays reachable instead of ending up behind the banner.
            .safeAreaInset(edge: .bottom) { AdBannerView(ads: ads) }
            .navigationTitle("Nixring")
            .navigationDestination(isPresented: $diagnostics) { DiagnosticsView() }
            .sheet(isPresented: $checking, onDismiss: {
                if completed { review.completed(allowRequest: canRequestReview) }
                completed = false
            }) {
                CheckNumberView(completed: $completed)
            }
            .reviewWhenIdle(review, isIdle: canRequestReview)
            #if DEBUG
            .onAppear {
                let env = ProcessInfo.processInfo.environment
                if env["NIXRING_SCREENSHOT"] == "1" {
                    checking = env["NIXRING_CHECK"] != nil
                    diagnostics = env["NIXRING_DIAGNOSTICS"] == "1"
                }
            }
            #endif
            .toolbar {
                if model.isPro { ToolbarItem(placement: .topBarTrailing) { ProBadge() } }
            }
        }
    }

    @ViewBuilder private var statusBanner: some View {
        if model.reloadFailed && model.callDirStatus == .enabled {
            Button("iOS couldn’t update your rules. Retry") { Task { await model.reloadDirectory() } }
                .foregroundStyle(Palette.amber).disabled(model.isReloading)
        } else if model.callDirStatus != .enabled {
            Button { model.openCallSettings() } label: {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.amber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.callDirStatus == .disabled
                             ? String(localized: "Call blocking is off")
                             : String(localized: "Check call blocking in Settings"))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.textPrimary)
                        Text("Enable Nixring in Settings to start blocking.")
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(Palette.textMuted)
                }
                .padding(14)
                .background(Palette.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.amber.opacity(0.3)))
            }
        } else if !model.hasRules {
            Text("Add your first number in Blocklist. Include + and the country code.")
                .font(.subheadline).foregroundStyle(Palette.textSecondary)
        }
    }

    private var protectionCard: some View {
        Card {
            VStack(spacing: 16) {
                Toggle(isOn: Binding(get: { model.data.settings.protectionEnabled },
                                     set: { model.setProtection($0) })) {
                    Label("Spam call blocking", systemImage: "phone.down.fill")
                }
                Divider().overlay(Palette.stroke)
                Toggle(isOn: Binding(get: { model.data.settings.smsFilterEnabled && model.isPro },
                                     set: { model.setSMSFilter($0) })) {
                    HStack(spacing: 6) {
                        Label("Junk text filter", systemImage: "message.badge.filled.fill")
                        if !model.isPro { ProBadge() }
                    }
                }
                Divider().overlay(Palette.stroke)
                Button { diagnostics = true } label: {
                    HStack {
                        Label("Protection status", systemImage: "waveform.path.ecg")
                        Spacer()
                        Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(Palette.textMuted)
                    }
                }
            }
            .tint(Palette.accent)
            .foregroundStyle(Palette.textPrimary)
        }
    }

    private var privacyCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label("Local matching", systemImage: "lock.shield.fill")
                    .font(.headline).foregroundStyle(Palette.accent)
                Text("Your contacts and blocklist stay on your iPhone. Nixring has no account. Pro blocklist updates download a public file. The free version loads Google ads. Pro removes these ads. App recommendations use daily aggregate counts of qualified views and App Store opens without user or device identifiers.")
                    .font(.subheadline).foregroundStyle(Palette.textSecondary)
            }
        }
    }

    private var upgradeCard: some View {
        Button { model.showPaywall = true } label: {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Unlock Nixring Pro").font(.headline).foregroundStyle(Palette.textPrimary)
                        Spacer(); ProBadge()
                    }
                    Text("Set a range, keep trusted callers on your whitelist and filter messages from unknown senders. Pro removes the ten-number limit and Google ads.")
                        .font(.subheadline).foregroundStyle(Palette.textSecondary)
                    Text("See plans →")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.accent).padding(.top, 2)
                }
            }
        }
    }
}
