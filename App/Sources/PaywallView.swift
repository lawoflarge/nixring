import SwiftUI
import NixringCore

struct PaywallView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: String?

    private var subs: SubscriptionManager { model.subs }
    private var state: PaywallState { subs.paywallState(preferred: selected ?? SubscriptionManager.weeklyID) }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                header
                featureList

                switch state {
                case .loading:
                    loadingBlock
                case .unavailable:
                    unavailableBlock
                case .ready(let plans, let active):
                    let choice = selected ?? active
                    planCards(plans: plans, active: choice)
                    if let plan = subs.plans.first(where: { $0.id == choice }) {
                        checkout(plan)
                    } else {
                        Text("Your selected plan is unavailable. Choose a different plan to continue.")
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                    }
                }

                if let message = subs.statusMessage {
                    Text(message)
                        .font(.footnote).foregroundStyle(subs.pendingApproval ? Palette.textSecondary : Palette.danger)
                        .multilineTextAlignment(.center)
                }
                if subs.pendingApproval {
                    Button("My request was declined") { Task { await subs.requestWasDeclined() } }
                        .disabled(subs.busy)
                }

                footerLinks
            }
            .padding(22)
            .padding(.top, 28)
        }
        .background(Palette.bg.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button { model.showPaywall = false } label: {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Palette.textMuted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
            .padding()
        }
        .task(id: subs.isRestoring) {
            if !subs.isRestoring { await subs.loadProducts() }
        }
        .onChange(of: state, initial: true) { _, state in
            if selected == nil, case .ready(_, let active) = state { selected = active }
        }
        .onChange(of: subs.isPro, initial: true) { _, isPro in if isPro { model.showPaywall = false } }
    }

    private var header: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(Palette.shieldGlow).frame(width: 150, height: 150)
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 54, weight: .bold)).foregroundStyle(Palette.accentGradient)
            }
            Text("Nixring Pro")
                .font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(Palette.textPrimary)
            Text("Block a range, then let a trusted caller through.")
                .font(.subheadline).foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
        }
    }

    private var featureList: some View {
        VStack(alignment: .leading, spacing: 12) {
            feature("person.badge.plus", "Block more than ten personal numbers")
            feature("message.badge.filled.fill", "Junk & scam text filtering")
            feature("slider.horizontal.3", "Block fixed-length ranges")
            feature("checkmark.seal.fill", "Whitelist real callers")
            feature("rectangle.slash", "Remove Google ads")
            Text("Free includes ten personal numbers and Google ads. With Pro, set up filtering in iOS for SMS and MMS from unknown senders. The optional public list currently has no confirmed numbers.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func feature(_ icon: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Palette.accent).frame(width: 26)
            Text(text).foregroundStyle(Palette.textPrimary)
            Spacer()
        }
    }

    // MARK: states

    private var loadingBlock: some View {
        VStack(spacing: 10) {
            ProgressView().tint(Palette.accent)
            Text("Loading plans…").font(.footnote).foregroundStyle(Palette.textSecondary)
        }
        .padding(.vertical, 32)
    }

    /// Reached whenever the App Store hands back no sellable product — offline, no App Store
    /// account, or the subscriptions simply aren't live. Never fake a price here.
    private var unavailableBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Plans unavailable", systemImage: "exclamationmark.triangle.fill")
                .font(.headline).foregroundStyle(Palette.textPrimary)
            Text("Nixring couldn’t load plans from the App Store. Check your connection and try again.")
                .font(.footnote).foregroundStyle(Palette.textSecondary)
            Button {
                Task { await subs.loadProducts() }
            } label: {
                Label("Try again", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .buttonStyle(.plain)
            .disabled(subs.busy)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.stroke))
            .foregroundStyle(Palette.accent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.stroke))
    }

    private func planCards(plans: [String], active: String) -> some View {
        VStack(spacing: 12) {
            ForEach(plans, id: \.self) { id in
                planCard(id: id, isSelected: id == active)
            }
            if plans.count < NixringProduct.all.count {
                Button("Check for other plans") { Task { await subs.loadProducts() } }
                    .font(.footnote)
            }
        }
        .disabled(subs.busy || subs.pendingApproval || subs.phase == .loading)
    }

    @ViewBuilder
    private func planCard(id: String, isSelected: Bool) -> some View {
        if let plan = subs.plans.first(where: { $0.id == id }) {
            let weekly = id == SubscriptionManager.weeklyID
            Button { selected = id } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(weekly ? String(localized: "Weekly") : String(localized: "Yearly"))
                            .font(.headline).foregroundStyle(Palette.textPrimary)
                        Text(plan.rate).font(.headline).foregroundStyle(Palette.textPrimary)
                        if let duration = plan.trialDescription {
                            Text(weekly
                                 ? String(localized: "Free for \(duration), then billed weekly")
                                 : String(localized: "Free for \(duration), then billed yearly"))
                                .font(.footnote).foregroundStyle(Palette.textSecondary)
                        }
                        if !weekly, let savings = subs.annualSavings {
                            let percentage = String(savings) + "%"
                            Text("Save \(percentage) vs. 52 weekly payments")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Palette.accent)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(isSelected ? Palette.accent : Palette.textMuted)
                }
                .multilineTextAlignment(.leading)
                .padding(16)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSelected ? Palette.accent : Palette.stroke, lineWidth: isSelected ? 2 : 1))
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }

    @ViewBuilder
    private func checkout(_ plan: SubscriptionManager.Plan) -> some View {
        if subs.busy || subs.phase == .loading {
            ProgressView(subs.isPurchasing
                         ? String(localized: "Confirming purchase…")
                         : String(localized: "Checking your subscription…"))
        } else if subs.canBuy {
            let presentation = model.paywallPresentation
            let displayed = subs.plans
            let title = plan.trialDescription.map { String(localized: "Start free trial · \($0)") }
                ?? String(localized: "Subscribe for \(plan.rate)")
            let terms = plan.trialDescription.map { String(localized: "Free for \($0), then \(plan.rate).") }
                ?? String(localized: "Your Apple Account is charged \(plan.rate) starting at confirmation.")
            Text(terms)
                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.textPrimary)
                .multilineTextAlignment(.center)
            PrimaryButton(title: title) {
                Task {
                    await model.purchase(plan, comparing: displayed, presentation: presentation) { selected == plan.id }
                }
            }
            Text("Renews automatically unless canceled at least 24 hours before the end of the current period. Manage or cancel in App Store settings.")
                .font(.footnote).foregroundStyle(Palette.textMuted).multilineTextAlignment(.center)
        }
    }

    private var footerLinks: some View {
        HStack(spacing: 18) {
            Button(subs.isRestoring ? String(localized: "Restoring…") : String(localized: "Restore purchases")) { Task { await model.restore() } }
                .disabled(subs.busy)
            Link("Terms", destination: AppLinks.terms)
            Link("Privacy", destination: AppLinks.privacy)
        }
        .font(.footnote).foregroundStyle(Palette.textSecondary)
    }
}
