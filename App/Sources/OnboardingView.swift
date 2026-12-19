import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var page = 0
    private let lastPage = 3

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    OnboardPanel(icon: "lock.shield.fill", title: "Your privacy, by design",
                                 lines: [
                                    "Choose the numbers you want to block. Add up to ten for free.",
                                    "Matching runs on your iPhone without uploading contacts or messages. The free app includes Google ads.",
                                 ]).tag(0)

                    OnboardPanel(icon: "phone.down.fill", title: "Turn on call blocking",
                                 lines: ["Enable Nixring in Settings. Then add unwanted callers to your Blocklist using the country code."],
                                 buttonTitle: "Open Call Settings",
                                 buttonAction: { model.openCallSettings() }).tag(1)

                    OnboardPanel(icon: "message.badge.filled.fill", title: "Filter texts with Pro",
                                 lines: [
                                    "Choose Nixring as your message filter in iOS, then turn on the filter in the app.",
                                    "Nixring checks SMS and MMS from unknown senders. Review Junk for missed messages.",
                                 ],
                                 buttonTitle: "Open Settings",
                                 buttonAction: openAppSettings).tag(2)

                    OnboardPanel(icon: "checkmark.seal.fill", title: "Check your rules",
                                 lines: [
                                    "Try a number in Shield to see how your list would handle it.",
                                    "Use Pro for trusted exceptions and ranges. A range can also block real callers.",
                                 ]).tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))

                VStack(spacing: 10) {
                    PrimaryButton(title: page == lastPage ? String(localized: "Open Nixring") : String(localized: "Continue"),
                                  systemImage: page == lastPage ? "checkmark" : nil) {
                        if page == lastPage { model.completeOnboarding() }
                        else { withAnimation { page += 1 } }
                    }
                    Button("Skip setup") { model.completeOnboarding() }
                        .font(.footnote).foregroundStyle(Palette.textMuted)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
        }
    }

    private func openAppSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

private struct OnboardPanel: View {
    let icon: String
    let title: LocalizedStringKey
    let lines: [LocalizedStringKey]
    var buttonTitle: LocalizedStringKey? = nil
    var buttonAction: (() -> Void)? = nil

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .frame(minHeight: max(0, proxy.size.height - 76))
                    .padding(.top, 16)
                    .padding(.bottom, 60) // Leave space for the page indicator.
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var content: some View {
        VStack(spacing: 24) {
            ZStack {
                Circle().fill(Palette.shieldGlow).frame(width: 184, height: 184)
                Image(systemName: icon)
                    .accessibilityHidden(true)
                    .font(.system(size: 68, weight: .semibold))
                    .foregroundStyle(Palette.accentGradient)
            }
            VStack(spacing: 14) {
                Text(title)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                    .multilineTextAlignment(.center)
                ForEach(lines.indices, id: \.self) { index in
                    Text(lines[index])
                        .font(.body)
                        .foregroundStyle(Palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 28)

            if let buttonTitle, let buttonAction {
                Button(action: buttonAction) {
                    Text(buttonTitle).fontWeight(.semibold)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 22).padding(.vertical, 12)
                        .background(Palette.surfaceHi, in: Capsule())
                        .foregroundStyle(Palette.accent)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}
