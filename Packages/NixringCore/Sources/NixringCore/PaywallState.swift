import Foundation

/// The App Store Connect product IDs, in one place so the paywall, the store client and the
/// tests cannot drift apart.
public enum NixringProduct {
    public static let weekly = "com.levinschwab.nixring.weekly"
    public static let yearly = "com.levinschwab.nixring.yearly"
    public static let all = [weekly, yearly]
    /// Display order stays independent of introductory offer eligibility.
    public static let displayOrder = [weekly, yearly]
}

public enum PaywallTerms {
    public enum Unit: String { case day, week, month, year }

    public static func freeTrial(eligible: Bool, isFreeTrial: Bool, unit: Unit,
                                 value: Int, count: Int) -> String? {
        guard eligible, isFreeTrial, value > 0, count > 0 else { return nil }
        let (duration, overflow) = value.multipliedReportingOverflow(by: count)
        guard !overflow else { return nil }
        return "\(duration) \(unit.rawValue)\(duration == 1 ? "" : "s")"
    }

    /// Compare standard billing periods only. Round down to avoid overstating savings.
    public static func annualSavings(weekly: Decimal, yearly: Decimal,
                                     weeklyCurrency: String, yearlyCurrency: String,
                                     weeklyGroup: String, yearlyGroup: String) -> Int? {
        guard !weekly.isNaN, !yearly.isNaN, weekly > 0, yearly > 0,
              !weeklyCurrency.isEmpty, weeklyCurrency == yearlyCurrency,
              !weeklyGroup.isEmpty, weeklyGroup == yearlyGroup else { return nil }
        let comparison = weekly * 52
        guard comparison > yearly else { return nil }
        var percentage = (comparison - yearly) * 100 / comparison
        var rounded = Decimal()
        NSDecimalRound(&rounded, &percentage, 0, .down)
        let result = NSDecimalNumber(decimal: rounded).intValue
        return (1..<100).contains(result) ? result : nil
    }
}

/// How far `SubscriptionManager.loadProducts()` has got.
///
/// Deliberately separate from "do we have products": `Product.products(for:)` does **not** throw
/// for IDs the App Store doesn't know — it silently omits them and returns success. A finished
/// load is therefore not the same thing as a sellable catalogue.
public enum StoreLoadPhase: Equatable {
    case idle
    case loading
    case loaded
    case failed
}

/// What the paywall should put on screen.
public enum PaywallState: Equatable {
    case loading
    /// Nothing is sellable — show a retry, never a price or a buy button.
    case unavailable
    case ready(plans: [String], selected: String)
}

public enum PaywallStateResolver {
    /// - Parameters:
    ///   - loadedIDs: product IDs StoreKit actually returned.
    ///   - preferred: the user's current pick; falls back to the first sellable plan.
    ///   - order: product IDs in display order. Anything not in `loadedIDs` is dropped.
    public static func resolve(phase: StoreLoadPhase,
                               loadedIDs: [String],
                               preferred: String,
                               order: [String]) -> PaywallState {
        let plans = order.filter { loadedIDs.contains($0) }
        guard let first = plans.first else {
            return (phase == .idle || phase == .loading) ? .loading : .unavailable
        }
        return .ready(plans: plans, selected: plans.contains(preferred) ? preferred : first)
    }
}
