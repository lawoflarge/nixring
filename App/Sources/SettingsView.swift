import SwiftUI
import CrossPromotionUI
import StoreReviewSupport
import NixringCore

struct SettingsView: View {
    var isActive = true
    @State private var promotions = AppPromotions.makeStore()
    @Environment(AppModel.self) private var model
    @Environment(AdsController.self) private var ads
    @Environment(\.scenePhase) private var scenePhase

    private var canShowPromotions: Bool {
        isActive && scenePhase == .active && ads.canShowAds
    }

    var body: some View {
        NavigationStack {
            PromotionViewport { viewport in
            List {
                if model.isPro { proActiveSection } else { upgradeSection }

                Section {
                    Text("The public list is separate from numbers you add. It currently has no confirmed spam entries. Pro can check for updates when you open Nixring.")
                        .font(.footnote).foregroundStyle(Palette.textSecondary)
                    Toggle("Auto-update blocklist",
                           isOn: Binding(get: { model.data.settings.autoUpdateEnabled },
                                         set: { on in Task { await model.setAutoUpdate(on) } }))
                    Button { Task { await model.updateRemoteList() } } label: {
                        HStack {
                            Text("Update now")
                            Spacer()
                            if model.isUpdatingList { ProgressView() }
                        }
                    }
                    .disabled(model.isUpdatingList)
                    if model.updateFailed {
                        Text("Couldn’t check for updates. Your saved list hasn’t changed.")
                            .foregroundStyle(Palette.amber)
                    }
                    if let updated = model.data.stats.lastUpdated {
                        Text("Last checked \(updated.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(Palette.textMuted)
                    }
                } header: {
                    Text("Public list · Pro")
                }
                .listRowBackground(Palette.surface)

                Section {
                    Toggle("Send all links to Junk",
                           isOn: Binding(get: { model.data.smsRules.blockAllLinks },
                                         set: { model.setBlockAllLinks($0) }))
                } header: {
                    Text("Text filtering · Pro")
                } footer: {
                    Text("Requires Nixring Pro and the iOS message filter. This may hide useful links in SMS and MMS from unknown senders. Check Junk in Messages.")
                }
                .listRowBackground(Palette.surface)

                if canShowPromotions, let promotions {
                    AppPromotionSection(store: promotions, viewport: viewport)
                }

                Section("Privacy & legal") {
                    Link(destination: AppLinks.privacy) { linkRow("Privacy Policy", "hand.raised.fill") }
                    Link(destination: AppLinks.terms) { linkRow("Terms of Use (EULA)", "doc.text.fill") }
                    Link(destination: AppLinks.support) { linkRow("Support", "questionmark.circle.fill") }
                    if let url = writeReviewURL(appID: 6792562928) {
                        Link(destination: url) { linkRow("Write a review", "square.and.pencil") }
                    }
                    // Only where consent was asked for, which is what the consent
                    // SDK reports, and only in answer to a tap, which is what it
                    // requires. The answer has to stay changeable.
                    if ads.isPrivacyOptionsRequired {
                        Button {
                            Task { await ads.showPrivacyOptionsForm() }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "slider.horizontal.3")
                                    .foregroundStyle(Palette.accent).frame(width: 24)
                                Text(ads.privacyRetry
                                     ? String(localized: "Retry advertising privacy choices")
                                     : String(localized: "Advertising privacy choices"))
                                    .foregroundStyle(Palette.textPrimary)
                                Spacer()
                            }
                        }
                        .disabled(!ads.canChangePrivacy)
                    }
                }
                .listRowBackground(Palette.surface)

                Section {
                    Button(model.subs.isRestoring ? String(localized: "Restoring…") : String(localized: "Restore purchases")) {
                        Task { await model.restore() }
                    }
                        .foregroundStyle(Palette.accent)
                        .disabled(model.subs.busy)
                    if let message = model.subs.statusMessage {
                        Text(message).font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                }
                .listRowBackground(Palette.surface)

                Section {
                    HStack {
                        Text("Version").foregroundStyle(Palette.textPrimary)
                        Spacer()
                        Text(appVersion).foregroundStyle(Palette.textMuted)
                    }
                }
                .listRowBackground(Palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Palette.bg.ignoresSafeArea())
            // Switches and links, nothing that could be interrupted. As an
            // inset, so the last row stays reachable.
            }
            .promotionLifecycle(promotions, isActive: canShowPromotions)
            .safeAreaInset(edge: .bottom) { AdBannerView(ads: ads) }
            .tint(Palette.accent)
            .navigationTitle("Settings")
        }
    }

    private var proActiveSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.accent).font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nixring Pro active").foregroundStyle(Palette.textPrimary).fontWeight(.semibold)
                    Text("Full protection unlocked. Thank you.").font(.footnote).foregroundStyle(Palette.textSecondary)
                }
            }
        }
        .listRowBackground(Palette.surface)
    }

    private var upgradeSection: some View {
        Section {
            Button { model.showPaywall = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles").foregroundStyle(Palette.accent).font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) { Text("Unlock Nixring Pro").foregroundStyle(Palette.textPrimary).fontWeight(.semibold); ProBadge() }
                        Text("Filter calls and texts on your iPhone.").font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.textMuted)
                }
            }
        }
        .listRowBackground(Palette.surface)
    }

    private func linkRow(_ title: LocalizedStringKey, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Palette.accent).frame(width: 24)
            Text(title).foregroundStyle(Palette.textPrimary)
            Spacer()
            Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Palette.textMuted)
        }
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}
