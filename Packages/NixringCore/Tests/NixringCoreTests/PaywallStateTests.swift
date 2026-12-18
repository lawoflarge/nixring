import XCTest
@testable import NixringCore

/// Regression tests for the defect that shipped in 1.0: the subscriptions were never approved,
/// `Product.products(for:)` therefore returned an empty array *without throwing*, and the paywall
/// rendered hardcoded prices over a buy button that silently did nothing.
final class PaywallStateTests: XCTestCase {

    private let weekly = NixringProduct.weekly
    private let yearly = NixringProduct.yearly

    private func resolve(_ phase: StoreLoadPhase,
                         _ loaded: [String],
                         preferred: String? = nil) -> PaywallState {
        PaywallStateResolver.resolve(phase: phase,
                                     loadedIDs: loaded,
                                     preferred: preferred ?? NixringProduct.weekly,
                                     order: NixringProduct.displayOrder)
    }

    func testIdleWithoutProductsIsLoading() {
        XCTAssertEqual(resolve(.idle, []), .loading)
    }

    func testLoadingWithoutProductsIsLoading() {
        XCTAssertEqual(resolve(.loading, []), .loading)
    }

    /// The actual 1.0 bug: the fetch succeeds, returns nothing, and we must not pretend to sell.
    func testLoadedWithoutProductsIsUnavailable() {
        XCTAssertEqual(resolve(.loaded, []), .unavailable)
    }

    func testFailedWithoutProductsIsUnavailable() {
        XCTAssertEqual(resolve(.failed, []), .unavailable)
    }

    func testLoadedWithBothProductsKeepsDisplayOrderAndPreferredSelection() {
        XCTAssertEqual(resolve(.loaded, [yearly, weekly]),
                       .ready(plans: NixringProduct.displayOrder, selected: weekly))
    }

    func testPreferredSelectionIsHonouredWhenAvailable() {
        XCTAssertEqual(resolve(.loaded, [yearly, weekly], preferred: yearly),
                       .ready(plans: NixringProduct.displayOrder, selected: yearly))
    }

    /// Only one of the two subscriptions got approved — sell that one, don't dead-end the paywall.
    func testPartialCatalogueFallsBackToAnAvailablePlan() {
        XCTAssertEqual(resolve(.loaded, [yearly], preferred: weekly),
                       .ready(plans: [yearly], selected: yearly))
    }

    /// A refresh must not blank out a paywall that already has something to show.
    func testReloadingWithProductsAlreadyLoadedStaysReady() {
        XCTAssertEqual(resolve(.loading, [weekly, yearly]),
                       .ready(plans: NixringProduct.displayOrder, selected: weekly))
    }

    func testReappearingWeeklyPlanDoesNotChangeTheVisibleYearlySelection() {
        guard case .ready(_, let selected) = resolve(.loaded, [yearly]) else {
            return XCTFail("Missing yearly plan")
        }
        XCTAssertEqual(resolve(.loaded, [weekly, yearly], preferred: selected),
                       .ready(plans: [weekly, yearly], selected: yearly))
    }

    func testSavingsAreRoundedDownFromComparableStandardPrices() {
        func savings(_ week: Decimal, _ year: Decimal, currency: String = "EUR", group: String = "plans") -> Int? {
            PaywallTerms.annualSavings(weekly: week, yearly: year, weeklyCurrency: "EUR", yearlyCurrency: currency,
                                       weeklyGroup: "plans", yearlyGroup: group)
        }
        XCTAssertEqual(savings(1, 25), 51)
        XCTAssertEqual(savings(1, 26), 50)
        XCTAssertEqual(savings(Decimal(string: "2.99")!, Decimal(string: "19.99")!), 87)
        XCTAssertNil(savings(0, 25))
        XCTAssertNil(savings(1, 0))
        XCTAssertNil(savings(1, 52))
        XCTAssertNil(savings(1, 54))
        XCTAssertNil(savings(1, Decimal(string: "51.99")!))
        XCTAssertNil(savings(1, 25, currency: "USD"))
        XCTAssertNil(savings(1, 25, group: "other"))
    }

    func testOnlyEligibleFreeTrialsGetAnAccurateDuration() {
        func duration(_ eligible: Bool, _ free: Bool, _ unit: PaywallTerms.Unit, _ value: Int, _ count: Int) -> String? {
            PaywallTerms.freeTrial(eligible: eligible, isFreeTrial: free, unit: unit, value: value, count: count)
        }
        XCTAssertNil(duration(false, true, .day, 3, 1))
        XCTAssertNil(duration(true, false, .day, 3, 1))
        XCTAssertNil(duration(true, true, .week, 0, 1))
        XCTAssertNil(duration(true, true, .month, 1, 0))
        XCTAssertNil(duration(true, true, .year, Int.max, 2))
        XCTAssertEqual(duration(true, true, .day, 3, 1), "3 days")
        XCTAssertEqual(duration(true, true, .week, 1, 1), "1 week")
        XCTAssertEqual(duration(true, true, .month, 2, 3), "6 months")
        XCTAssertEqual(duration(true, true, .year, 1, 1), "1 year")
    }

    func testUnknownIDsInTheStoreResponseAreIgnored() {
        XCTAssertEqual(resolve(.loaded, [weekly, "com.levinschwab.nixring.lifetime"]),
                       .ready(plans: [weekly], selected: weekly))
    }

    func testProductIDsMatchAppStoreConnect() {
        XCTAssertEqual(NixringProduct.weekly, "com.levinschwab.nixring.weekly")
        XCTAssertEqual(NixringProduct.yearly, "com.levinschwab.nixring.yearly")
        XCTAssertEqual(NixringProduct.all.count, 2)
        XCTAssertEqual(Set(NixringProduct.displayOrder), Set(NixringProduct.all))
    }
}
