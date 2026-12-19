import Foundation
import SwiftUI
import Observation
import CallKit
import NixringCore

/// Single source of truth for the UI. Owns the App-Group-persisted `NixringData`, the
/// StoreKit subscription state, and the Call Directory status, and keeps the extension
/// in sync (save + reload) on every change.
@Observable
@MainActor
final class AppModel {
    static let appGroupID = "group.com.levinschwab.nixring"
    private static let onboardedKey = "nixring.hasOnboarded"

    var data: NixringData
    private(set) var hasStorageError = false
    private(set) var reloadFailed = false
    private(set) var isReloading = false
    private var needsReload = false
    private(set) var updateFailed = false
    var callDirStatus: CXCallDirectoryManager.EnabledStatus = .unknown
    var hasOnboarded = false
    private(set) var paywallPresentation: UUID?
    var showPaywall = false {
        didSet {
            if oldValue != showPaywall { paywallPresentation = showPaywall ? UUID() : nil }
        }
    }
    private(set) var bundled: [BlocklistEntry] = []
    private(set) var isUpdatingList = false

    let subs = SubscriptionManager()
    private let store = AppGroupStore(groupID: AppModel.appGroupID)

    init() {
        data = .empty
        #if DEBUG
        if ProcessInfo.processInfo.environment["NIXRING_SCREENSHOT"] == "1" {
            applyScreenshotStateIfNeeded()
            return
        }
        #endif
        do {
            data = try store.read()
        } catch {
            hasStorageError = true
        }
        hasOnboarded = UserDefaults.standard.bool(forKey: AppModel.onboardedKey)
        subs.onEntitlementChanged = { [weak self] in self?.syncProFlag() }
    }

    var isPro: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["NIXRING_PRO"] == "1" { return true }
        #endif
        return subs.isPro
    }

    /// Ads also wait during purchases, restores, and unresolved approvals.
    ///
    /// Only the advertising asks for this. Everything else may read `isPro` and
    /// see a subscriber as free for a moment, because it only unlocks a feature
    /// slightly late. Advertising is the other way round: it would show a
    /// consent form and a banner to somebody who has already paid.
    var isProIfKnown: Bool? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["NIXRING_PRO"] == "1" { return true }
        #endif
        return subs.isPro ? true : (subs.isVerifiedFree ? false : nil)
    }

    /// Initial tab (screenshot automation only; 0 in release).
    var initialTab: Int {
        #if DEBUG
        return Int(ProcessInfo.processInfo.environment["NIXRING_TAB"] ?? "0") ?? 0
        #else
        return 0
        #endif
    }

    /// Counts configured numbers once, with trusted exceptions applied. Excludes ranges.
    var exactCount: Int {
        var preview = data
        preview.settings.protectionEnabled = true
        return CallDirectoryBuilder.build(data: preview, bundled: bundled, maxGenerated: 0).blocked.count
    }

    var hasRules: Bool {
        exactCount > 0 || (data.settings.hasPro() && data.callRules.contains(where: \.enabled))
    }

    var callProtectionActive: Bool {
        !hasStorageError && !reloadFailed && !isReloading && !needsReload && hasRules &&
            data.settings.protectionEnabled && callDirStatus == .enabled
    }

    // MARK: lifecycle

    func bootstrap() async {
        #if DEBUG
        if ProcessInfo.processInfo.environment["NIXRING_SCREENSHOT"] == "1" { return }
        #endif
        bundled = BundledBlocklist.loadBundled(from: .main)
        // Refresh installed CallKit entries after an upgrade even with automatic downloads off.
        await reloadDirectory()
        await subs.refreshEntitlements()
        if data.settings.autoUpdateEnabled && isPro { await updateRemoteList() }
    }

    #if DEBUG
    private func applyScreenshotStateIfNeeded() {
        let env = ProcessInfo.processInfo.environment
        guard env["NIXRING_SCREENSHOT"] == "1" else { return }
        hasOnboarded = true
        data.settings.protectionEnabled = true
        data.settings.smsFilterEnabled = true
        data.settings.isPro = isPro
        data.customBlocklist = [
            BlocklistEntry(e164: "+12025550144"),
            BlocklistEntry(e164: "+12025550105"),
            BlocklistEntry(e164: "+12025550189"),
        ]
        if isPro {
            data.whitelist = [WhitelistEntry(e164: "+12025550142", label: "Bike shop")]
            data.callRules = [CallRule(prefix: "1202555014", suffixDigits: 1)]
        }
        callDirStatus = .enabled
        if env["NIXRING_PAYWALL"] == "1" { showPaywall = true }
    }
    #endif

    func refresh() async {
        #if DEBUG
        // The initializer seeded the sample once. Replacing it on activation
        // changes rule IDs and correctly invalidates an open number check.
        if ProcessInfo.processInfo.environment["NIXRING_SCREENSHOT"] == "1" { return }
        #endif
        if hasStorageError { await retryStorage() }
        await subs.refreshEntitlements()
        let previous = callDirStatus
        await refreshStatus()
        if callDirStatus == .enabled && (previous != .enabled || reloadFailed) { await reloadDirectory() }
    }

    func refreshStatus() async {
        #if DEBUG
        if ProcessInfo.processInfo.environment["NIXRING_SCREENSHOT"] == "1" {
            callDirStatus = .enabled
            return
        }
        #endif
        callDirStatus = await ProtectionController.status()
    }

    private func syncProFlag() {
        guard let verified = subs.access.extensionGrant else { return }
        let deadline = subs.extensionDeadline.map {
            Date(timeIntervalSince1970: $0.timeIntervalSince1970.rounded(.down))
        }
        let grant = verified && (deadline ?? .distantPast) > Date.now
        guard data.settings.isPro != grant || data.settings.proUntil != deadline else { return }
        apply {
            $0.settings.isPro = grant
            $0.settings.proUntil = deadline
        }
    }

    func retryStorage() async {
        do {
            data = try store.read()
            hasStorageError = false
            syncProFlag()
            await reloadDirectory()
        } catch {
            hasStorageError = true
        }
    }

    @discardableResult
    private func apply(reload: Bool = true, _ edit: (inout NixringData) -> Void) -> Bool {
        guard !hasStorageError else { return false }
        var next = data
        edit(&next)
        #if DEBUG
        if ProcessInfo.processInfo.environment["NIXRING_SCREENSHOT"] == "1" {
            data = next
            return true
        }
        #endif
        guard store.save(next) else {
            hasStorageError = true
            return false
        }
        data = next
        if reload {
            needsReload = true
            Task { await reloadDirectory() }
        }
        return true
    }

    func reloadDirectory() async {
        guard !hasStorageError else { return }
        if isReloading { needsReload = true; return }
        isReloading = true
        defer { isReloading = false }
        repeat {
            needsReload = false
            await refreshStatus()
            guard callDirStatus == .enabled else { return }
            #if DEBUG
            if ProcessInfo.processInfo.environment["NIXRING_SCREENSHOT"] == "1" { return }
            #endif
            do {
                try await ProtectionController.reload()
                reloadFailed = false
            } catch {
                reloadFailed = true
            }
        } while needsReload
    }

    func completeOnboarding() {
        guard apply({ $0.settings.protectionEnabled = true }) else { return }
        hasOnboarded = true
        UserDefaults.standard.set(true, forKey: Self.onboardedKey)
    }

    // MARK: mutations

    enum AddResult { case ok, invalid, duplicate, needsPro, unavailable }

    func addCustomNumber(_ raw: String) -> AddResult {
        guard let e164 = PhoneNumber.international(raw) else { return .invalid }
        if data.customBlocklist.contains(where: { $0.e164 == e164 }) { return .duplicate }
        if !isPro && data.customBlocklist.count >= Entitlement.freeCustomNumberLimit { return .needsPro }
        return apply { $0.customBlocklist.append(BlocklistEntry(e164: e164)) } ? .ok : .unavailable
    }

    func removeCustom(_ offsets: IndexSet) { apply { $0.customBlocklist.remove(atOffsets: offsets) } }

    func addWhitelist(_ raw: String) -> AddResult {
        guard isPro else { return .needsPro }
        guard let e164 = PhoneNumber.international(raw) else { return .invalid }
        if data.whitelist.contains(where: { $0.e164 == e164 }) { return .duplicate }
        return apply { $0.whitelist.append(WhitelistEntry(e164: e164)) } ? .ok : .unavailable
    }

    func removeWhitelist(_ offsets: IndexSet) { apply { $0.whitelist.remove(atOffsets: offsets) } }

    func addRule(prefix raw: String, suffixDigits: Int) -> AddResult {
        guard isPro else { return .needsPro }
        guard (1...5).contains(suffixDigits),
              let prefix = PhoneNumber.international(raw, suffixDigits: suffixDigits) else { return .invalid }
        let digits = String(prefix.dropFirst())
        if data.callRules.contains(where: { $0.prefix == digits && $0.suffixDigits == suffixDigits }) { return .duplicate }
        return apply { $0.callRules.append(CallRule(prefix: digits, suffixDigits: suffixDigits)) } ? .ok : .unavailable
    }

    func removeRule(_ offsets: IndexSet) { apply { $0.callRules.remove(atOffsets: offsets) } }

    func setProtection(_ on: Bool) { apply { $0.settings.protectionEnabled = on } }

    func setSMSFilter(_ on: Bool) {
        if on && !isPro { showPaywall = true; return }
        apply(reload: false) { $0.settings.smsFilterEnabled = on }
    }

    func setBlockAllLinks(_ on: Bool) {
        if on && !isPro { showPaywall = true; return }
        apply(reload: false) { $0.smsRules.blockAllLinks = on }
    }

    func setAutoUpdate(_ on: Bool) async {
        if on && !isPro { showPaywall = true; return }
        guard apply(reload: false, { $0.settings.autoUpdateEnabled = on }) else { return }
        if on { await updateRemoteList() }
    }

    func updateRemoteList() async {
        guard isPro else { showPaywall = true; return }
        guard !isUpdatingList, !hasStorageError else { return }
        isUpdatingList = true
        updateFailed = false
        defer { isUpdatingList = false }
        guard let entries = await RemoteBlocklist.fetch() else { updateFailed = true; return }
        guard isPro else { return }
        apply(reload: entries != data.cachedRemote) {
            $0.cachedRemote = entries
            $0.remoteVersion = BundledBlocklist.formatVersion
            $0.stats.lastUpdated = Date()
        }
    }

    // MARK: purchases

    func purchase(_ plan: SubscriptionManager.Plan, comparing plans: [SubscriptionManager.Plan],
                  presentation: UUID?, isSelected: () -> Bool) async {
        guard let presentation else { return }
        await subs.purchase(plan, comparing: plans) {
            self.paywallPresentation == presentation && isSelected() && UIApplication.shared.applicationState == .active
        }
        if isPro { showPaywall = false }
    }
    func restore() async {
        await subs.restore()
        if isPro { showPaywall = false }
    }

    func openCallSettings() { ProtectionController.openSettings() }
}
