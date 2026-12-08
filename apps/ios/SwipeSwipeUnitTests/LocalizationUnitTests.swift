import XCTest

@testable import SwipeSwipe

/// Unit cases for S07-A38: the Ukrainian localization covers every English key, keeps each format
/// specifier, gives every plural the Ukrainian categories and names the gallery "Галерея".
final class LocalizationUnitTests: XCTestCase {
    private func bundle(_ language: String) throws -> Bundle {
        let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"), "\(language).lproj")
        return try XCTUnwrap(Bundle(path: path))
    }

    private func table(_ language: String, _ name: String, _ type: String) throws -> [String: Any] {
        let url = try XCTUnwrap(try bundle(language).url(forResource: name, withExtension: type), "\(language) \(name)")
        return try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: Any], "\(language) \(name) reads")
    }

    private static let specifier = try? NSRegularExpression(pattern: "%(?:[0-9]+\\$)?[@dlf]")

    private func specifiers(_ text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        return (Self.specifier?.matches(in: text, range: range) ?? []).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }.sorted()
    }

    func testUnitS07A38_ukrainianHasEveryKeyWithTheSameSpecifiers() throws {
        let english = try table("en", "Localizable", "strings")
        let ukrainian = try table("uk", "Localizable", "strings")
        XCTAssertEqual(Set(ukrainian.keys), Set(english.keys), "every key in both languages")
        for (key, value) in english {
            guard let english = value as? String, let translated = ukrainian[key] as? String else { continue }
            XCTAssertFalse(translated.isEmpty, key)
            XCTAssertEqual(specifiers(translated), specifiers(english), "format specifiers of \(key)")
        }
        XCTAssertEqual(ukrainian["gallery.title"] as? String, "Галерея")
        XCTAssertEqual(english["gallery.title"] as? String, "Gallery")

        let permission = try table("uk", "InfoPlist", "strings")
        XCTAssertEqual(
            Set(permission.keys), Set(try table("en", "InfoPlist", "strings").keys), "the Photos prompt is translated")
    }

    func testUnitS07A38_ukrainianPluralsUseOneFewManyOther() throws {
        let english = try table("en", "Localizable", "stringsdict")
        let ukrainian = try table("uk", "Localizable", "stringsdict")
        XCTAssertEqual(Set(ukrainian.keys), Set(english.keys))
        for (key, value) in ukrainian {
            let entry = try XCTUnwrap(value as? [String: Any], key)
            let rule = try XCTUnwrap(entry["count"] as? [String: Any], key)
            for category in ["one", "few", "many", "other"] {
                let form = try XCTUnwrap(rule[category] as? String, "\(key) \(category)")
                XCTAssertEqual(specifiers(form), ["%d"], "\(key) \(category)")
            }
        }
        let format = try bundle("uk").localizedString(forKey: "gallery.group.count", value: nil, table: nil)
        let locale = Locale(identifier: "uk_UA")
        XCTAssertEqual(String(format: format, locale: locale, 1), "1 знімок екрана")
        XCTAssertEqual(String(format: format, locale: locale, 3), "3 знімки екрана")
        XCTAssertEqual(String(format: format, locale: locale, 5), "5 знімків екрана")
        XCTAssertEqual(String(format: format, locale: locale, 21), "21 знімок екрана")
    }
}
