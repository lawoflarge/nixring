import SwiftUI

@main
struct NixringApp: App {
    @State private var model: AppModel
    @State private var ads: AdsController

    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        _ads = State(initialValue: AdsController(configuration: .nixring) {
            model.isProIfKnown == false && !model.showPaywall
        })
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                // Nil until the first entitlement check has answered, so a
                // subscriber never sees the consent form or a banner flash by.
                .adKit(ads, isPremium: model.showPaywall ? nil : model.isProIfKnown)
                .preferredColorScheme(.dark)
                .tint(Palette.accent)
                .task { await model.bootstrap() }
        }
    }
}
