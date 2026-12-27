import SwiftUI
import NixringCore

struct BlocklistView: View {
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $tab) {
                    Text("Numbers").tag(0)
                    Text("Whitelist").tag(1)
                    Text("Rules").tag(2)
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Blocklist section")
                .padding(16)

                switch tab {
                case 0: NumbersList()
                case 1: WhitelistList()
                default: RulesList()
                }
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("Blocklist")
            #if DEBUG
            .onAppear {
                let env = ProcessInfo.processInfo.environment
                if env["NIXRING_SCREENSHOT"] == "1", let index = Int(env["NIXRING_LIST"] ?? "") {
                    tab = index
                }
            }
            #endif
        }
    }
}

// MARK: - Numbers

private struct NumbersList: View {
    @Environment(AppModel.self) private var model
    @Environment(AdsController.self) private var ads
    @State private var input = ""
    @State private var alertText: String?
    @FocusState private var isTyping: Bool

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Add a number to block", text: $input)
                        .keyboardType(.phonePad)
                        .environment(\.layoutDirection, .leftToRight)
                        .focused($isTyping)
                        .foregroundStyle(Palette.textPrimary)
                    Button("Add") { add() }
                        .disabled(input.isEmpty)
                        .foregroundStyle(input.isEmpty ? Palette.textMuted : Palette.accent)
                }
                .listRowBackground(Palette.surface)
            } footer: {
                Text("Include + and the country code. For example, +1 202 555 0142.")
                if !model.isPro {
                    Text("Free plan uses the first \(Entitlement.freeCustomNumberLimit) numbers. \(model.data.customBlocklist.count) saved.")
                }
            }

            Section {
                if model.data.customBlocklist.isEmpty {
                    Text("Add a number you recognize as spam. You can remove it with a swipe.")
                        .foregroundStyle(Palette.textSecondary)
                        .listRowBackground(Palette.surface)
                } else {
                    ForEach(Array(model.data.customBlocklist.enumerated()), id: \.element.id) { index, entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.e164).foregroundStyle(Palette.textPrimary)
                                .environment(\.layoutDirection, .leftToRight)
                            if model.data.whitelist.contains(where: { $0.e164 == entry.e164 }) {
                                Text("Trusted exception").font(.caption).foregroundStyle(Palette.success)
                            } else if !model.data.settings.hasPro() && index >= Entitlement.freeCustomNumberLimit {
                                Text("Outside the free limit").font(.caption).foregroundStyle(Palette.amber)
                            }
                        }
                        .listRowBackground(Palette.surface)
                    }
                    .onDelete { model.removeCustom($0) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        // An inset rather than a row: a row would be inside the list, where the
        // swipe to delete runs, and a banner is the last thing a finger sliding
        // across a number should meet. Hidden while the phone pad is open, so
        // nothing sits next to the keys somebody is typing a number on.
        .safeAreaInset(edge: .bottom) {
            if !isTyping { AdBannerView(ads: ads) }
        }
        .alert(alertText ?? "", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func add() {
        switch model.addCustomNumber(input) {
        case .ok:
            input = ""
            // The number is normalised, checked, stored and handed to the call
            // directory extension. That is the completed action of this screen,
            // and the moment right after it is its only pause. The keyboard goes
            // first, so a full screen ad never lands on an open phone pad.
            isTyping = false
            ads.recordAction()
            ads.presentInterstitialIfAllowed()
        case .invalid: alertText = String(localized: "Enter a full number with + or 00 and its country code.")
        case .duplicate: alertText = String(localized: "That number is already on your list."); input = ""
        case .needsPro: model.showPaywall = true
        case .unavailable: break
        }
    }
}

// MARK: - Whitelist

private struct WhitelistList: View {
    @Environment(AppModel.self) private var model
    @State private var input = ""
    @State private var alertText: String?

    var body: some View {
        if !model.isPro && model.data.whitelist.isEmpty {
            ProGate(title: "Whitelist real callers",
                    message: "Keep the people you trust from ever being blocked. Available with Nixring Pro.")
        } else {
            List {
                if model.isPro {
                    Section {
                        HStack {
                            TextField("Add a trusted number", text: $input)
                                .keyboardType(.phonePad).foregroundStyle(Palette.textPrimary)
                                .environment(\.layoutDirection, .leftToRight)
                            Button("Add") { add() }
                                .disabled(input.isEmpty)
                                .foregroundStyle(input.isEmpty ? Palette.textMuted : Palette.accent)
                        }
                        .listRowBackground(Palette.surface)
                    } footer: {
                        Text("Include + and the country code. Trusted numbers override every Nixring block, even a range.")
                    }
                } else {
                    Section {
                        Text("These exceptions still override blocks. Swipe to remove one. Pro is required to add another.")
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                        Button("See Pro plans") { model.showPaywall = true }
                    }
                    .listRowBackground(Palette.surface)
                }
                Section {
                    if model.data.whitelist.isEmpty {
                        Text("No trusted numbers yet.").foregroundStyle(Palette.textSecondary)
                            .listRowBackground(Palette.surface)
                    } else {
                        ForEach(model.data.whitelist) { entry in
                            Text(entry.e164).foregroundStyle(Palette.textPrimary)
                                .environment(\.layoutDirection, .leftToRight)
                                .listRowBackground(Palette.surface)
                        }
                        .onDelete { model.removeWhitelist($0) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .alert(alertText ?? "", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func add() {
        switch model.addWhitelist(input) {
        case .ok: input = ""
        case .invalid: alertText = String(localized: "Enter a full number with + or 00 and its country code.")
        case .duplicate: alertText = String(localized: "That number is already trusted."); input = ""
        case .needsPro: model.showPaywall = true
        case .unavailable: break
        }
    }
}

// MARK: - Rules

private struct RulesList: View {
    @Environment(AppModel.self) private var model
    @State private var prefix = ""
    @State private var suffix = 1
    @State private var alertText: String?

    var body: some View {
        if !model.isPro && model.data.callRules.isEmpty {
            ProGate(title: "Prefix rules",
                    message: "Block a fixed range of repeated callers. You can exempt a trusted number with Pro.")
        } else {
            List {
                if model.isPro {
                    Section("Add a prefix rule") {
                        TextField("Prefix, e.g. +1 202 555 014", text: $prefix)
                            .keyboardType(.phonePad).foregroundStyle(Palette.textPrimary)
                            .environment(\.layoutDirection, .leftToRight)
                            .listRowBackground(Palette.surface)
                        Stepper("Trailing digits: \(suffix)  (\(rangeSize) numbers)", value: $suffix, in: 1...5)
                            .foregroundStyle(Palette.textPrimary)
                            .listRowBackground(Palette.surface)
                        if let normalized = PhoneNumber.international(prefix, suffixDigits: suffix) {
                            Text("\(normalized + String(repeating: "0", count: suffix)) to \(normalized + String(repeating: "9", count: suffix))")
                                .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.accent)
                                .listRowBackground(Palette.surface)
                        }
                        Text("Include + and the country code. A range can block real callers too. Add trusted numbers first. Range expansion stops at 300,000 total blocks.")
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                            .listRowBackground(Palette.surface)
                        Button("Add rule") { add() }
                            .disabled(prefix.isEmpty)
                            .foregroundStyle(prefix.isEmpty ? Palette.textMuted : Palette.accent)
                            .listRowBackground(Palette.surface)
                    }
                } else {
                    Section {
                        Text("Saved ranges are inactive without Pro. Swipe to remove a range.")
                            .font(.footnote).foregroundStyle(Palette.textSecondary)
                        Button("See Pro plans") { model.showPaywall = true }
                    }
                    .listRowBackground(Palette.surface)
                }
                Section {
                    if model.data.callRules.isEmpty {
                        Text("No rules yet.").foregroundStyle(Palette.textSecondary)
                            .listRowBackground(Palette.surface)
                    } else {
                        ForEach(model.data.callRules) { rule in
                            VStack(alignment: .leading, spacing: 2) {
                                if let label = rule.label {
                                    Text(label).foregroundStyle(Palette.textPrimary)
                                } else {
                                    Text(verbatim: "+" + rule.prefix)
                                        .foregroundStyle(Palette.textPrimary)
                                        .environment(\.layoutDirection, .leftToRight)
                                }
                                Text("Range +\(rule.prefix) and \(rule.suffixDigits) more digits")
                                    .font(.caption).foregroundStyle(Palette.textSecondary)
                            }
                            .listRowBackground(Palette.surface)
                        }
                        .onDelete { model.removeRule($0) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .alert(alertText ?? "", isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private var rangeSize: Int { Int(pow(10.0, Double(suffix))) }

    private func add() {
        switch model.addRule(prefix: prefix, suffixDigits: suffix) {
        case .ok: prefix = ""
        case .invalid: alertText = String(localized: "Include + and the country code. The complete number can have at most 15 digits.")
        case .duplicate: alertText = String(localized: "That prefix rule already exists."); prefix = ""
        case .needsPro: model.showPaywall = true
        case .unavailable: break
        }
    }
}

// MARK: - Pro gate

private struct ProGate: View {
    @Environment(AppModel.self) private var model
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 56)).foregroundStyle(Palette.accentGradient)
            Text(title).font(.title3.weight(.bold)).foregroundStyle(Palette.textPrimary)
            Text(message)
                .font(.subheadline).foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center).padding(.horizontal, 40)
            PrimaryButton(title: String(localized: "Unlock Nixring Pro"), systemImage: "sparkles") { model.showPaywall = true }
                .padding(.horizontal, 40)
            Spacer(); Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.bg.ignoresSafeArea())
    }
}
