import AppTrackingTransparency
import SwiftUI
@preconcurrency import GoogleMobileAds
@preconcurrency import UserMessagingPlatform

/// Zugriff auf die Ansichtshierarchie, in zwei getrennten Bedeutungen.
///
/// Die Unterscheidung ist kein Feinschliff. Ein Banner haelt seinen
/// `rootViewController` schwach. Wird dort der oberste **praesentierte** Controller
/// eingetragen und dieser verschwindet spaeter, ist die Referenz nil und der Klick auf
/// das Banner oeffnet nichts mehr. Ein Vollbild dagegen laesst sich nicht von einem
/// Controller praesentieren, der bereits etwas praesentiert.
@MainActor
enum AdKitWindow {

    /// Der Wurzel-Controller des Schluesselfensters. Fuer `BannerView.rootViewController`.
    static func keyWindowRoot() -> UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }?
            .rootViewController
    }

    /// Der oberste tatsaechlich praesentierte Controller. Fuer Vollbildanzeigen und
    /// fuer die UMP-Formulare.
    static func topPresented() -> UIViewController? {
        var top = keyWindowRoot()
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

/// Die Startsequenz fuer Werbung, in genau dieser Reihenfolge:
///
/// 1. UMP-Einwilligung einholen (`requestConsentInfoUpdate`, danach das Formular, falls noetig)
/// 2. ATT-Dialog anzeigen
/// 3. erst dann `MobileAds.shared.start()`
///
/// Die Reihenfolge fordert Google. Sie umzudrehen bedeutet, dass das SDK bereits laeuft,
/// bevor die Einwilligung vorliegt.
///
/// `start()` ist idempotent: nur der erste Aufruf laeuft durch. Das ist noetig, weil der
/// Aufruf an `scenePhase == .active` haengt und diese Phase mehrfach eintritt.
@MainActor
@Observable
final class AdConsentCoordinator {

    /// Einwilligung liegt vor und das SDK laeuft. Erst dann darf irgendetwas geladen werden.
    private var authorized = false
    var canShowAds: Bool { authorized && !privacyRetry && canRequest }

    private var canRequest: Bool {
        switch ConsentInformation.shared.privacyOptionsRequirementStatus {
        case .required, .notRequired: return ConsentInformation.shared.canRequestAds
        default: return false
        }
    }

    /// Der Nutzer muss seine Einwilligung aendern koennen. Steuert den Eintrag
    /// "Datenschutzeinstellungen" in den App-Einstellungen. Pflicht nach DSGVO.
    private(set) var isPrivacyOptionsRequired = false
    private static let retryKey = "nixring.privacyChoicesPending"
    private(set) var privacyRetry = UserDefaults.standard.bool(forKey: retryKey) {
        didSet { UserDefaults.standard.set(privacyRetry, forKey: Self.retryKey) }
    }

    private var sdkStarted = false

    /// Kurze Wartezeit vor den Systemdialogen. iOS verwirft den ATT-Dialog
    /// stillschweigend, wenn er angefordert wird, bevor die Szene sichtbar aktiv ist.
    /// Der Wert stammt aus zinsklar/App/Sources/Services/AdService.swift:43.
    private static let promptDelay: UInt64 = 600_000_000

    /// Every suspension point may cross a purchase, restore, or scene change.
    func start(whileEligible eligible: () -> Bool) async {
        guard eligible(), !privacyRetry, !canShowAds else { return }
        authorized = false
        do {
            try await Task.sleep(nanoseconds: Self.promptDelay)
            guard eligible(), AdKitWindow.topPresented() != nil else { return }
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
            guard recordRequirement(), eligible(), let root = AdKitWindow.topPresented() else { return }
            try await ConsentForm.loadAndPresentIfRequired(from: root)
            guard recordRequirement(), eligible(), ConsentInformation.shared.canRequestAds else { return }
            if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
                _ = await ATTrackingManager.requestTrackingAuthorization()
            }
            guard eligible(), canRequest, ATTrackingManager.trackingAuthorizationStatus != .notDetermined else { return }
            if !sdkStarted {
                _ = await MobileAds.shared.start()
                sdkStarted = true
            }
            authorized = eligible() && canRequest
        } catch {
            authorized = false
        }
    }

    /// Keep a known privacy control even if access changes during the update.
    private func recordRequirement() -> Bool {
        switch ConsentInformation.shared.privacyOptionsRequirementStatus {
        case .required: isPrivacyOptionsRequired = true
        case .notRequired: isPrivacyOptionsRequired = false
        default: return false
        }
        return true
    }

    func showPrivacyOptionsForm() async {
        guard isPrivacyOptionsRequired || privacyRetry else { return }
        // Even a missing presenter or interrupted edit must keep the previous
        // choice from silently authorizing more requests after relaunch.
        privacyRetry = true
        authorized = false
        guard UIApplication.shared.applicationState == .active, AdKitWindow.topPresented() != nil else { return }
        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
            guard recordRequirement(), UIApplication.shared.applicationState == .active,
                  let root = AdKitWindow.topPresented() else { return }
            if isPrivacyOptionsRequired {
                try await ConsentForm.presentPrivacyOptionsForm(from: root)
                guard recordRequirement() else { return }
            }
            privacyRetry = false
        } catch {
            return
        }
    }
}
