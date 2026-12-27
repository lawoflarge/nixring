import SwiftUI
import NixringCore

/// A local preview of configured rules. No call lookup, history access or address book.
struct CheckNumberView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Binding var completed: Bool
    @State private var input = ""
    @State private var query: String?
    @State private var match: CallDirectoryBuilder.Match?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Who would get through?").font(.title2.bold())
                            Text("Check a number against your rules without adding it to your list.")
                                .foregroundStyle(Palette.textSecondary)
                            TextField("+1 202 555 0142", text: $input)
                                .environment(\.layoutDirection, .leftToRight)
                                .keyboardType(.phonePad).focused($focused)
                                .textContentType(.telephoneNumber)
                                .font(.title3.monospacedDigit())
                                .padding().background(Palette.bgElevated, in: RoundedRectangle(cornerRadius: 12))
                                .accessibilityLabel("Number with country code")
                                .onChange(of: input) { _, _ in
                                    if PhoneNumber.international(input) != query { clearResult() }
                                }
                            if !input.isEmpty && PhoneNumber.international(input) == nil {
                                Text("Start with + or 00 and the country code. Leave out the domestic trunk prefix.")
                                    .font(.footnote).foregroundStyle(Palette.amber)
                            }
                            PrimaryButton(title: String(localized: "Check my rules"), systemImage: "magnifyingglass",
                                          enabled: PhoneNumber.international(input) != nil && query == nil) {
                                focused = false
                                query = PhoneNumber.international(input)
                            }
                        }
                    }
                    if let match, let query {
                        result(match, number: query)
                    } else if query != nil {
                        ProgressView("Checking your list…")
                    }
                    Label("Checked here on your iPhone. The number isn’t saved or sent anywhere.",
                          systemImage: "lock.fill")
                        .foregroundStyle(Palette.textSecondary).font(.footnote)
                }
                .padding(20)
            }
            .nixringBackground()
            .navigationTitle("Check a number")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .task(id: query) {
            guard let query else { return }
            let answer = await CallDirectoryBuilder.preview(query, data: model.data, bundled: model.bundled)
            guard !Task.isCancelled, self.query == query, let answer else { return }
            match = answer
            completed = true
        }
        .onChange(of: model.data) { _, _ in clearResult() }
        .onChange(of: phase) { _, phase in
            if phase != .active { clearResult(); input = "" }
        }
        #if DEBUG
        .onAppear {
            let env = ProcessInfo.processInfo.environment
            if env["NIXRING_SCREENSHOT"] == "1", let sample = env["NIXRING_CHECK"] {
                input = sample
                query = PhoneNumber.international(sample)
            }
        }
        #endif
    }

    private func clearResult() {
        query = nil
        match = nil
    }

    private func result(_ match: CallDirectoryBuilder.Match, number: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                switch match {
                case .trusted:
                    Label("Trusted exception", systemImage: "checkmark.shield.fill")
                        .font(.title2.bold()).foregroundStyle(Palette.success)
                    Text("This caller is on your whitelist. Nixring lets it through even inside a blocked range.")
                case .blocked:
                    Label("Block match", systemImage: "phone.down.fill")
                        .font(.title2.bold()).foregroundStyle(Palette.amber)
                    Text("Your list or a range includes this number.")
                case .noMatch:
                    Label("No block match", systemImage: "phone.fill")
                        .font(.title2.bold()).foregroundStyle(Palette.accent)
                    Text("None of your current Nixring blocks match this number.")
                }
                Text(number).font(.headline.monospacedDigit())
                    .environment(\.layoutDirection, .leftToRight)
                Text(model.callProtectionActive
                     ? String(localized: "This checks Nixring rules only. Other iPhone settings can still silence calls.")
                     : String(localized: "Preview only. Check Protection status before relying on these rules."))
                    .font(.footnote).foregroundStyle(Palette.textSecondary)
                Button("Check another number") { clearResult(); input = ""; focused = true }
                    .frame(minHeight: 44)
            }
        }
    }
}
