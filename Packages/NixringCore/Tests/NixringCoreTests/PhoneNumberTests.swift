import XCTest
@testable import NixringCore

final class PhoneNumberTests: XCTestCase {
    func testInternationalInputUsesASCIIDigitsForTheSameNumber() {
        for input in ["+١ (٢٠٢) ٥٥٥-٠١٤٢", "۰۰۱ ۲۰۲ ۵۵۵ ۰۱۴۲", "+১ ২০২ ৫৫৫ ০১৪২",
                      "+१ २०२ ५५५ ०१४२", "＋１ ２０２ ５５５ ０１４２", "+1 ٢٠٢ 555 0142"] {
            XCTAssertEqual(PhoneNumber.international(input), "+12025550142", input)
        }
        XCTAssertEqual(PhoneNumber.international("+١ ٢٠٢ ٥٥٥ ٠١", suffixDigits: 2), "+120255501")
        XCTAssertNil(PhoneNumber.international("+١٢٣٤٥٦٧٨٩٠١٢٣٤", suffixDigits: 2))
    }

    func testInternationalInputRejectsAmbiguousNumbersAndHiddenFormatting() {
        for input in ["٠١٢٣٤٥٦٧٨٩", "+٠١٢٣٤٥٦", "+49 (٠)30 123456", "+١٢٠٢+٥٥٥",
                      "+١٢٠٢x٥٥٥", "+1 202 55² 0142", "+1 202 55⑤ 0142",
                      "+1 202 55五 0142", "+1 202 55\u{202e}50142", "+1 202 555\u{FE0F}\u{20E3} 0142"] {
            XCTAssertNil(PhoneNumber.international(input), input)
        }
    }

    func testNormalizePlus() {
        XCTAssertEqual(PhoneNumber.normalize("+49 170 1234567"), "+491701234567")
    }
    func testNormalizeDoubleZero() {
        XCTAssertEqual(PhoneNumber.normalize("0049 170 1234567"), "+491701234567")
    }
    func testNormalizeNationalTrunk() {
        XCTAssertEqual(PhoneNumber.normalize("0170 1234567"), "+491701234567")
    }
    func testNormalizeNationalTrunkCustomCountryCode() {
        XCTAssertEqual(PhoneNumber.normalize("0170 1234567", defaultCountryCode: "44"), "+441701234567")
    }
    func testNormalizeShortNationalPrependsCountryCode() {
        XCTAssertEqual(PhoneNumber.normalize("1234567"), "+491234567")
    }
    func testNormalizeLongBareKeptAsIs() {
        XCTAssertEqual(PhoneNumber.normalize("12345678901"), "+12345678901")
    }
    func testNormalizeStripsFormatting() {
        XCTAssertEqual(PhoneNumber.normalize("+49 (170) 123-45-67"), "+491701234567")
    }
    func testNormalizeNoDigits() {
        XCTAssertNil(PhoneNumber.normalize("call me!"))
    }
    func testInt64FromE164() {
        XCTAssertEqual(PhoneNumber.int64("+491701234567"), 491701234567)
    }
    func testInt64Normalizing() {
        XCTAssertEqual(PhoneNumber.int64(normalizing: "0170 1234567"), 491701234567)
    }
    func testInt64TooLongReturnsNil() {
        XCTAssertNil(PhoneNumber.int64("1234567890123456789012"))
    }
    func testInt64EmptyReturnsNil() {
        XCTAssertNil(PhoneNumber.int64("++"))
    }
}
