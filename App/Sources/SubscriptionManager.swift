import Foundation
import StoreKit
import Observation
import NixringCore

/// Native StoreKit 2 subscription manager. No RevenueCat, no server — entitlement is read
/// straight from `Transaction.currentEntitlements`. Owning either product grants Pro.
@Observable
@MainActor
final class SubscriptionManager {
    nonisolated static let weeklyID = NixringProduct.weekly
    nonisolated static let yearlyID = NixringProduct.yearly
    var productIDs: [String] { NixringProduct.all }

    struct Plan: Equatable {
        let product: Product
        let group: String
        let trial: String?

        var id: String { product.id }
        var currency: String { product.priceFormatStyle.currencyCode }
        var rate: String {
            id == NixringProduct.weekly
                ? String(localized: "\(product.displayPrice)/week")
                : String(localized: "\(product.displayPrice)/year")
        }

        // Keep the validated trial unchanged for checkout comparisons.
        var trialDescription: String? {
            guard let trial, let offer = product.subscription?.introductoryOffer else { return self.trial }
            // freeTrial has already checked these factors for overflow.
            let quantity = offer.period.value * offer.periodCount
            let amount = String(quantity)
            switch offer.period.unit {
            case .day: return quantity == 1 ? String(localized: "1 day") : String(localized: "\(amount) days")
            case .week: return quantity == 1 ? String(localized: "1 week") : String(localized: "\(amount) weeks")
            case .month: return quantity == 1 ? String(localized: "1 month") : String(localized: "\(amount) months")
            case .year: return quantity == 1 ? String(localized: "1 year") : String(localized: "\(amount) years")
            @unknown default: return trial
            }
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.id == rhs.id && lhs.group == rhs.group && lhs.trial == rhs.trial &&
            lhs.currency == rhs.currency && lhs.product.price == rhs.product.price &&
            lhs.product.displayPrice == rhs.product.displayPrice
        }

        init?(_ product: Product) async {
            guard product.type == .autoRenewable, product.price > 0, !product.displayPrice.isEmpty,
                  let info = product.subscription, !info.subscriptionGroupID.isEmpty else { return nil }
            let period = info.subscriptionPeriod
            switch (product.id, period.unit, period.value) {
            case (NixringProduct.weekly, .week, 1), (NixringProduct.weekly, .day, 7),
                 (NixringProduct.yearly, .year, 1), (NixringProduct.yearly, .month, 12):
                break
            default: return nil
            }
            self.product = product
            group = info.subscriptionGroupID
            guard let offer = info.introductoryOffer else { trial = nil; return }
            let unit: PaywallTerms.Unit
            switch offer.period.unit {
            case .day: unit = .day
            case .week: unit = .week
            case .month: unit = .month
            case .year: unit = .year
            @unknown default: trial = nil; return
            }
            trial = PaywallTerms.freeTrial(eligible: await info.isEligibleForIntroOffer,
                                           isFreeTrial: offer.paymentMode == .freeTrial && offer.price == 0,
                                           unit: unit, value: offer.period.value, count: offer.periodCount)
        }
    }

    private(set) var plans: [Plan] = []
    private(set) var phase: StoreLoadPhase = .idle
    private(set) var access: SubscriptionAccess = .notChecked
    var extensionDeadline: Date? { receipts.values.map(\.deadline).max() }
    private var checksInFlight = 0
    private var sceneIsActive = true
    private var needsFreshCheck = true
    @ObservationIgnored private var sceneRevision = 0
    var checking: Bool { checksInFlight > 0 }
    private(set) var isPurchasing = false
    private(set) var isRestoring = false
    private(set) var errorMessage: String?

    // Ask to Buy can complete after the app exits. This marker only blocks a
    // second order and ads. It can never grant access.
    private static let approvalKey = "nixring.awaitingApproval"
    private(set) var pendingApproval = UserDefaults.standard.bool(forKey: approvalKey) {
        didSet { UserDefaults.standard.set(pendingApproval, forKey: Self.approvalKey) }
    }
    private static let verificationKey = "nixring.verifyPurchase"
    private var needsVerification = UserDefaults.standard.bool(forKey: verificationKey) {
        didSet { UserDefaults.standard.set(needsVerification, forKey: Self.verificationKey) }
    }

    private struct Receipt {
        let transaction: Transaction
        let deadline: Date
        var reconcileBy: ContinuousClock.Instant?
    }

    @ObservationIgnored private var receipts: [UInt64: Receipt] = [:]
    @ObservationIgnored private var revokedIDs = Set<UInt64>()
    @ObservationIgnored private var deadlineTask: Task<Void, Never>?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored var onEntitlementChanged: (() -> Void)?

    var isPro: Bool { access == .pro }
    var busy: Bool { checking || isPurchasing || isRestoring }
    var isVerifiedFree: Bool {
        sceneIsActive && !needsFreshCheck && access == .free && !busy && !pendingApproval && !needsVerification
    }
    var canBuy: Bool { isVerifiedFree && phase == .loaded }
    var statusMessage: String? {
        if let errorMessage { return errorMessage }
        if pendingApproval { return String(localized: "Your purchase is waiting for approval. Pro will unlock automatically once approved.") }
        if !busy && !isPro && (needsVerification || access == .unknown) {
            return String(localized: "Your subscription couldn’t be verified. Restore purchases to check again.")
        }
        return nil
    }

    init() {
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                guard let self else { return }
                await self.receive(update)
            }
        }
    }
    deinit {
        updatesTask?.cancel()
        deadlineTask?.cancel()
    }

    var annualSavings: Int? {
        guard let week = plans.first(where: { $0.id == Self.weeklyID }),
              let year = plans.first(where: { $0.id == Self.yearlyID }) else { return nil }
        return PaywallTerms.annualSavings(weekly: week.product.price, yearly: year.product.price,
                                          weeklyCurrency: week.currency, yearlyCurrency: year.currency,
                                          weeklyGroup: week.group, yearlyGroup: year.group)
    }

    func loadProducts() async {
        guard phase != .loading, !isPurchasing, !isRestoring else { return }
        await fetchPlans()
    }

    private func fetchPlans() async {
        phase = .loading
        do {
            var next: [Plan] = []
            for product in try await Product.products(for: productIDs) {
                if let plan = await Plan(product) { next.append(plan) }
            }
            plans = NixringProduct.displayOrder.compactMap { id in next.first { $0.id == id } }
            phase = .loaded
        } catch {
            plans = []
            phase = .failed
        }
    }

    func paywallState(preferred: String) -> PaywallState {
        PaywallStateResolver.resolve(phase: phase,
                                     loadedIDs: plans.map(\.id),
                                     preferred: preferred,
                                     order: NixringProduct.displayOrder)
    }

    func purchase(_ shown: Plan, comparing displayed: [Plan], whilePresented: () -> Bool) async {
        guard canBuy, plans == displayed, plans.contains(shown), whilePresented() else { return }
        isPurchasing = true
        errorMessage = nil
        defer { finishAction() }

        // Reconfirm the exact offer the customer saw before invoking StoreKit.
        await fetchPlans()
        guard plans == displayed, let current = plans.first(where: { $0.id == shown.id }) else {
            errorMessage = String(localized: "The available plans changed. Review the current terms before subscribing.")
            return
        }
        await scan()
        guard sceneIsActive, !needsFreshCheck, !checking, access == .free, !pendingApproval, !needsVerification,
              !Task.isCancelled, whilePresented() else { return }

        do {
            switch try await current.product.purchase() {
            case .success(let result):
                await receive(result, expected: current.id)
                if !isPro {
                    errorMessage = String(localized: "We couldn’t confirm Pro access. Restore purchases to check again.")
                }
            case .pending:
                if !isPro { pendingApproval = true }
            case .userCancelled:
                break
            @unknown default:
                needsVerification = true
            }
        } catch StoreKitError.userCancelled {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func restore() async {
        guard !busy else { return }
        isRestoring = true
        errorMessage = nil
        defer { finishAction() }
        do {
            let before = revision
            try await AppStore.sync()
            guard revision == before else { return }
            await scan(afterRestore: true)
            if !checking, access == .free, !pendingApproval, !needsVerification {
                errorMessage = String(localized: "No active Nixring Pro subscription on this Apple Account.")
            }
        } catch StoreKitError.userCancelled {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// A declined Ask to Buy request may have no transaction update.
    func requestWasDeclined() async {
        guard pendingApproval, !busy else { return }
        await scan()
        if !checking, access == .free, !needsVerification {
            pendingApproval = false
            errorMessage = nil
        }
    }

    func setSceneActive(_ active: Bool) {
        sceneIsActive = active
        if !active {
            sceneRevision += 1
            needsFreshCheck = true
        }
    }

    private func finishAction() {
        isPurchasing = false
        isRestoring = false
        if sceneIsActive && needsFreshCheck {
            Task { await refreshEntitlements() }
        }
    }

    func refreshEntitlements() async {
        needsFreshCheck = true
        guard sceneIsActive, !isPurchasing, !isRestoring else { return }
        let currentScene = sceneRevision
        await scan()
        if sceneIsActive, sceneRevision == currentScene, !Task.isCancelled { needsFreshCheck = false }
    }

    private func receive(_ result: VerificationResult<Transaction>, expected: String? = nil) async {
        let transaction: Transaction
        switch result {
        case .unverified(let disputed, _):
            if expected != nil || productIDs.contains(disputed.productID) {
                revision += 1
                needsVerification = true
            }
            return
        case .verified(let signed):
            guard productIDs.contains(signed.productID), signed.productType == .autoRenewable,
                  expected == nil || expected == signed.productID else {
                if expected != nil && !isPro { needsVerification = true }
                return
            }
            transaction = signed
        }

        let id = transaction.id
        if transaction.revocationDate != nil || transaction.isUpgraded {
            // Record the signed refund before any suspension. A stale purchase
            // result or snapshot for this exact transaction cannot resurrect it.
            revoke(id)
            await transaction.finish()
            await scan()
            return
        }
        guard !revokedIDs.contains(id) else { return }
        checksInFlight += 1
        defer { checksInFlight -= 1 }
        let status = await entitlement(transaction)
        guard !revokedIDs.contains(id) else { return }
        revision += 1
        switch status {
        case .active(let deadline):
            guard deadline > .now else { return }
            let reconcileBy = receipts[id] == nil ? ContinuousClock.now.advanced(by: .seconds(4)) : receipts[id]?.reconcileBy
            receipts[id] = Receipt(transaction: transaction, deadline: deadline, reconcileBy: reconcileBy)
            publish()
        case .revoked:
            revoke(id)
            await scan()
        case .expired:
            if receipts.removeValue(forKey: id) != nil { publish(unresolved: true) }
            await scan()
        case .unknown:
            if !isPro { needsVerification = true }
            return
        }
        await transaction.finish()
    }

    private func revoke(_ id: UInt64) {
        revokedIDs.insert(id)
        if receipts.removeValue(forKey: id) != nil { publish(unresolved: true) }
    }

    /// Keep a signed approval through a short propagation gap, but never
    /// through a refund, expiration, or a fresh empty scan after its deadline.
    private func scan(afterRestore: Bool = false, expired: [Transaction] = []) async {
        revision += 1
        let start = revision
        let started = ContinuousClock.now
        checksInFlight += 1
        defer { checksInFlight -= 1 }
        var inputs = Dictionary(uniqueKeysWithValues: expired.map { ($0.id, $0) })
        var uncertain = Set<UInt64>()
        var signed: [UInt64: Receipt] = [:]
        for await result in Transaction.currentEntitlements {
            switch result {
            case .verified(let transaction) where productIDs.contains(transaction.productID):
                if transaction.revocationDate != nil || transaction.isUpgraded { revoke(transaction.id) }
                inputs[transaction.id] = transaction
            case .unverified(let transaction, _) where productIDs.contains(transaction.productID):
                uncertain.insert(transaction.id)
            default: break
            }
        }
        for (id, transaction) in inputs where !revokedIDs.contains(id) {
            switch await entitlement(transaction) {
            case .active(let deadline): signed[id] = Receipt(transaction: transaction, deadline: deadline)
            case .revoked: revoke(id)
            case .unknown: uncertain.insert(id)
            case .expired: break
            }
        }
        guard start == revision, !Task.isCancelled else { return }
        for (id, receipt) in receipts where signed[id] == nil {
            if uncertain.contains(id) {
                var previous = receipt
                if let deadline = previous.reconcileBy, started >= deadline { previous.reconcileBy = nil }
                signed[id] = previous
            } else if inputs[id] == nil && receipt.reconcileBy.map({ started < $0 }) == true {
                signed[id] = receipt
            }
        }
        receipts = signed
        let disputed = !uncertain.subtracting(revokedIDs).isEmpty
        if disputed {
            needsVerification = true
        } else if afterRestore {
            needsVerification = false
        }
        publish(unresolved: disputed)
    }

    private func publish(unresolved: Bool = false) {
        receipts = receipts.filter { !revokedIDs.contains($0.key) && $0.value.deadline > .now }
        access = receipts.isEmpty ? (unresolved ? .unknown : .free) : .pro
        if isPro {
            pendingApproval = false
            if !unresolved { needsVerification = false }
            errorMessage = nil
        }
        onEntitlementChanged?()
        scheduleDeadline()
    }

    private func scheduleDeadline() {
        deadlineTask?.cancel()
        deadlineTask = nil
        let next = receipts.values.map { receipt -> ContinuousClock.Instant in
            let expiry = ContinuousClock.now.advanced(by: .seconds(max(0, receipt.deadline.timeIntervalSinceNow)))
            return min(expiry, receipt.reconcileBy ?? expiry)
        }.min()
        guard let next else { return }
        deadlineTask = Task { [weak self] in
            do { try await Task.sleep(until: next, clock: .continuous) } catch { return }
            guard let self, !Task.isCancelled else { return }
            deadlineTask = nil
            let expired = receipts.values.filter { $0.deadline <= .now }.map(\.transaction)
            if !expired.isEmpty {
                // Invalidate the extension flag as well as the UI. Keep ads
                // suspended until we know if a signed grace period applies.
                publish(unresolved: true)
            }
            await scan(expired: expired)
            // A dispute can supersede this scan without publishing a new
            // receipt. Keep the remaining signed deadlines armed.
            if deadlineTask == nil, !receipts.isEmpty { scheduleDeadline() }
        }
    }

    private enum Entitlement { case active(Date), expired, revoked, unknown }

    private func entitlement(_ transaction: Transaction) async -> Entitlement {
        guard transaction.revocationDate == nil, !transaction.isUpgraded else { return .revoked }
        guard transaction.productType == .autoRenewable, let expiry = transaction.expirationDate else { return .unknown }
        if expiry > .now { return .active(expiry) }

        // A grace period must belong to this exact verified subscription.
        guard let status = await transaction.subscriptionStatus,
              case .verified(let signed) = status.transaction,
              signed.id == transaction.id, signed.originalID == transaction.originalID,
              signed.productID == transaction.productID, signed.productType == .autoRenewable,
              signed.subscriptionGroupID == transaction.subscriptionGroupID else { return .unknown }
        guard signed.revocationDate == nil, !signed.isUpgraded else { return .revoked }
        guard case .verified(let renewal) = status.renewalInfo,
              renewal.originalTransactionID == transaction.originalID,
              renewal.currentProductID == transaction.productID else { return .unknown }
        switch status.state {
        case .revoked: return .revoked
        case .expired, .inBillingRetryPeriod: return .expired
        case .inGracePeriod:
            guard let end = renewal.gracePeriodExpirationDate else { return .unknown }
            return end > .now ? .active(end) : .expired
        case .subscribed:
            guard let end = signed.expirationDate, end > .now else { return .unknown }
            return .active(end)
        default: return .unknown
        }
    }
}
