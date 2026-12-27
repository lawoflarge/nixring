import Foundation
import XCTest

final class LocalizationCatalogTests: XCTestCase {
    private struct Catalog: Decodable {
        struct Unit: Decodable {
            let state: String
            let value: String
        }
        struct Variant: Decodable {
            let stringUnit: Unit
        }
        struct Translation: Decodable {
            let stringUnit: Unit?
            let variations: [String: [String: Variant]]?
        }
        struct Entry: Decodable {
            let localizations: [String: Translation]
        }
        let strings: [String: Entry]
    }

    private let languages: Set<String> = [
        "ar", "bn", "ca", "cs", "da", "de", "el", "en", "es", "es-MX", "fi", "fr",
        "fr-CA", "gu", "he", "hi", "hr", "hu", "id", "it", "ja", "kn", "ko", "ml",
        "mr", "ms", "nb", "nl", "or", "pa", "pl", "pt-BR", "pt-PT", "ro", "ru", "sk",
        "sl", "sv", "ta", "te", "th", "tr", "uk", "ur", "vi", "zh-Hans", "zh-Hant",
    ]

    private func read(_ path: String) throws -> Catalog {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let url = tests.appendingPathComponent("../../../../\(path).xcstrings")
        return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    }

    private func placeholders(_ text: String) -> [String] {
        text.matches(of: #/%(?:[1-9]\d*\$)?(?:@|lld|%)/#).map { String($0.output) }.sorted()
    }

    func testAppCatalogsCoverPhoneSetupAndPurchaseTerms() throws {
        for path in ["App/Sources/Localizable", "App/Sources/InfoPlist", "App/Sources/CrossPromotion"] {
            let catalog = try read(path)
            XCTAssertFalse(catalog.strings.isEmpty)
            for (key, entry) in catalog.strings {
                let english = try XCTUnwrap(entry.localizations["en"])
                let expected = placeholders(english.stringUnit?.value ?? key)
                let missing = languages.subtracting(entry.localizations.keys)
                guard missing.isEmpty else { return XCTFail("\(path) · \(key) missing \(missing.count) languages") }
                for (language, copy) in entry.localizations {
                    let units: [Catalog.Unit]
                    if let unit = copy.stringUnit {
                        units = [unit]
                    } else {
                        let plural = try XCTUnwrap(copy.variations?["plural"])
                        XCTAssertNotNil(plural["other"])
                        units = plural.values.map(\.stringUnit)
                    }
                    for unit in units {
                        XCTAssertEqual(unit.state, "translated", "\(language) · \(key)")
                        XCTAssertFalse(unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        XCTAssertEqual(placeholders(unit.value), expected, "\(language) · \(key)")
                        XCTAssertEqual(unit.value.filter { $0 == "%" }.count, expected.count, "\(language) · \(key)")
                    }
                }
            }
        }
    }

    func testTrialPeriodsUseCountAwareLabels() throws {
        let catalog = try read("App/Sources/Localizable")
        for unit in ["days", "weeks", "months", "years"] {
            let entry = try XCTUnwrap(catalog.strings["%lld \(unit)"])
            for language in languages {
                let forms = try XCTUnwrap(entry.localizations[language]?.variations?["plural"], "\(language) · \(unit)")
                XCTAssertNotNil(forms["other"])
                if language == "ar" {
                    XCTAssertEqual(Set(forms.keys), ["zero", "one", "two", "few", "many", "other"])
                }
            }
        }
    }

    func testExtensionNamesStayDistinctInSettings() throws {
        let calls = try read("CallDirectory/InfoPlist")
        let messages = try read("MessageFilter/InfoPlist")
        for language in languages {
            let a = try XCTUnwrap(calls.strings["CFBundleDisplayName"]?.localizations[language]?.stringUnit)
            let b = try XCTUnwrap(messages.strings["CFBundleDisplayName"]?.localizations[language]?.stringUnit)
            XCTAssertEqual(a.state, "translated")
            XCTAssertEqual(b.state, "translated")
            XCTAssertTrue(a.value.hasPrefix("Nixring "))
            XCTAssertTrue(b.value.hasPrefix("Nixring "))
            XCTAssertNotEqual(a.value, b.value)
        }
    }
}
