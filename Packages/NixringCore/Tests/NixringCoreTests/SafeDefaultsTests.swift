import XCTest
@testable import NixringCore

final class SafeDefaultsTests: XCTestCase {
    private let sample = "+12025550142"

    func testPreviewIgnoresTheSwitchAndMatchesTheInstalledList() async {
        var config = NixringData(whitelist: [WhitelistEntry(e164: sample)],
                                 callRules: [CallRule(prefix: "1202555014", suffixDigits: 1)],
                                 settings: NixringSettings(protectionEnabled: false, isPro: true))
        let trusted = await CallDirectoryBuilder.preview(sample, data: config, bundled: [])
        let blocked = await CallDirectoryBuilder.preview("+1 202 555 0143", data: config, bundled: [])
        let other = await CallDirectoryBuilder.preview("+12025550150", data: config, bundled: [])
        let invalid = await CallDirectoryBuilder.preview("202-555-0142", data: config, bundled: [])
        XCTAssertEqual(trusted, .trusted)
        XCTAssertEqual(blocked, .blocked)
        XCTAssertEqual(other, .noMatch)
        XCTAssertNil(invalid)
        XCTAssertEqual(CallDirectoryBuilder.build(data: config, bundled: []), .empty)
        config.settings.isPro = false
        let expired = await CallDirectoryBuilder.preview("+12025550143", data: config, bundled: [])
        XCTAssertEqual(expired, .noMatch)
    }

    func testVerifiedFreeClearsPreviousProAccessEvenDuringARefresh() {
        var config = NixringData(callRules: [CallRule(prefix: "1202555014", suffixDigits: 1)],
                                 settings: NixringSettings(isPro: true))
        let pending = SubscriptionAccess.notChecked
        config.settings.isPro = pending.extensionGrant ?? config.settings.isPro
        XCTAssertTrue(config.settings.isPro)
        let verified = SubscriptionAccess.free
        config.settings.isPro = verified.extensionGrant ?? config.settings.isPro
        XCTAssertFalse(config.settings.isPro)
        XCTAssertEqual(CallDirectoryBuilder.build(data: config, bundled: []), .empty)
        XCTAssertEqual(SubscriptionAccess.pro.extensionGrant, true)
    }

    func testExpiryKeepsPaidRulesOffUntilGraceIsVerified() {
        var config = NixringData(callRules: [CallRule(prefix: "1202555014", suffixDigits: 1)],
                                 settings: NixringSettings(isPro: true))
        let deadline = Date.now.addingTimeInterval(-60)
        config.settings.proUntil = deadline
        XCTAssertTrue(config.settings.hasPro(at: deadline.addingTimeInterval(-1)))
        XCTAssertFalse(config.settings.hasPro(at: deadline))
        XCTAssertEqual(CallDirectoryBuilder.build(data: config, bundled: []), .empty)
        let expired = SubscriptionAccess.unknown
        config.settings.isPro = expired.extensionGrant ?? config.settings.isPro
        XCTAssertFalse(config.settings.isPro)
        config.settings.isPro = SubscriptionAccess.pro.extensionGrant == true
        config.settings.proUntil = .now.addingTimeInterval(3600)
        XCTAssertEqual(CallDirectoryBuilder.build(data: config, bundled: []).blocked.count, 10)
    }

    func testNewEntriesRequireExplicitInternationalFormat() {
        for entry in ["202-555-0142", "030 555", "+", "004", "+00123", "+49 (0)30 1234567",
                      "+1202+555", "+1abc2025550142", "+1234567890123456", "+1 202 555 0142 ext 3"] {
            XCTAssertNil(PhoneNumber.international(entry), entry)
        }
        XCTAssertEqual(PhoneNumber.international("+1 (202) 555-0142"), sample)
        XCTAssertEqual(PhoneNumber.international("0049 30 123456"), "+4930123456")
        XCTAssertEqual(PhoneNumber.international("+1 202 555 01", suffixDigits: 2), "+120255501")
        XCTAssertNil(PhoneNumber.international("+120255501421", suffixDigits: 4))
        XCTAssertNil(PhoneNumber.international("+12025550142", suffixDigits: -1))
    }

    func testOnlyReviewedPublicEntriesCanReachTheDirectory() {
        func read(_ json: String) -> [BlocklistEntry]? {
            BundledBlocklist.reviewed(Data(json.utf8), source: .remote)
        }
        XCTAssertNil(read(#"{"version":1,"entries":[{"e164":"+12025550142","label":"Fake"}]}"#))
        XCTAssertNil(read(#"{"version":2,"entries":[{"e164":"+12025550142"}]}"#))
        XCTAssertNil(read(#"{"version":2,"entries":[{"e164":"+12025550142","confirmed":false}]}"#))
        XCTAssertNil(read(#"{"version":2,"entries":[{"e164":"2025550142","confirmed":true}]}"#))
        XCTAssertNil(read(#"{"version":2,"entries":[{"e164":"+12025550142","confirmed":true},{"e164":"+12025550142","confirmed":true}]}"#))
        XCTAssertEqual(read(#"{"version":2,"entries":[]}"#), [])
        XCTAssertEqual(read(#"{"version":2,"entries":[{"e164":"+12025550142","confirmed":true}]}"#),
                       [BlocklistEntry(e164: sample, source: .remote)])
        var data = NixringData(settings: NixringSettings(isPro: true))
        data.cachedRemote = [BlocklistEntry(e164: sample, source: .remote)]
        data.remoteVersion = nil
        XCTAssertEqual(CallDirectoryBuilder.build(data: data, bundled: []), .empty)
    }

    func testUnreadableStorageCannotBeReplacedByAnEmptyUpdate() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppGroupStore(containerURL: root)
        XCTAssertEqual(try store.read(), .empty)
        let file = root.appendingPathComponent(AppGroupStore.defaultFileName)
        let damaged = Data("invalid".utf8)
        try damaged.write(to: file)
        XCTAssertThrowsError(try store.read())
        _ = store.update { $0.settings.protectionEnabled = false }
        XCTAssertEqual(try Data(contentsOf: file), damaged)
    }

    func testSalePunctuationDoesNotSwallowWords() {
        XCTAssertEqual(SmsFilterEngine.classify(sender: "x", body: "Save 25% off today", rules: SmsRules()), .promotion)
        XCTAssertEqual(SmsFilterEngine.classify(sender: "x", body: "This is ideal.", rules: SmsRules()), .allow)
    }

    func testCodesAndAccountNoticesAreNotJunkWithoutSuspiciousEvidence() {
        for text in ["Your OTP is 123456", "One time password for your login attempt: 122333",
                     "Your bank account has a new statement", "Your parcel arrives today",
                     "Urgent care appointment confirmed", "That sounds ideal."] {
            XCTAssertEqual(SmsFilterEngine.classify(sender: "x", body: text, rules: SmsRules()), .allow, text)
        }
        XCTAssertEqual(SmsFilterEngine.classify(sender: "x", body: "Your OTP is 123456. Visit bit.ly/x",
                                                rules: SmsRules()), .junk)
    }

    func testExistingLocalChoicesSurviveReadingAnOldInstall() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = AppGroupStore(containerURL: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let custom = BlocklistEntry(e164: sample)
        let cached = BlocklistEntry(e164: "+12025550143", source: .remote)
        let exception = WhitelistEntry(e164: "+12025550144")
        let config = NixringData(customBlocklist: [custom], whitelist: [exception],
                                 settings: NixringSettings(isPro: true), cachedRemote: [cached])
        XCTAssertTrue(store.save(config))
        let file = root.appendingPathComponent(AppGroupStore.defaultFileName)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        object.removeValue(forKey: "remoteVersion")
        var rules = try XCTUnwrap(object["smsRules"] as? [String: Any])
        rules["keywords"] = [
            "verify your account", "suspended", "click the link", "urgent", "act now",
            "gift card", "you have won", "you've won", "claim your prize", "congratulations you",
            "bank account", "unusual activity", "confirm your identity", "package could not",
            "delivery fee", "customs fee", "your parcel", "reactivate", "crypto", "bitcoin",
            "investment opportunity", "final notice", "outstanding payment", "tax refund",
            "social security", "one time password for", "otp is", "login attempt",
        ]
        rules["blockAllLinks"] = true
        object["smsRules"] = rules
        try JSONSerialization.data(withJSONObject: object).write(to: file)
        let loaded = store.load()
        XCTAssertEqual(loaded.customBlocklist, [custom])
        XCTAssertEqual(loaded.whitelist, [exception])
        XCTAssertTrue(loaded.cachedRemote.isEmpty)
        XCTAssertFalse(loaded.settings.isPro)
        XCTAssertTrue(loaded.smsRules.blockAllLinks)
        XCTAssertEqual(SmsFilterEngine.classify(sender: "x", body: "Your OTP is 123456", rules: loaded.smsRules), .allow)
        XCTAssertEqual(CallDirectoryBuilder.build(data: loaded, bundled: []).blocked, [12025550142])
    }
}
