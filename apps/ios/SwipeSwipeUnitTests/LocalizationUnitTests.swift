import CoreData
import SwiftUI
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

/// Unit cases for S07 r15: the in-app language (S07-A60), its formats and its saved choice; Profile padding
/// (S07-A59), Swipe Hints in Help (S07-A61) and Photo After Marking (S07-A62).
@MainActor
final class LanguageUnitTests: XCTestCase {
    override func tearDown() {
        AppLanguage.current = .english
        super.tearDown()
    }

    func testUnitS07A60_englishUntilChosenThenSavedAndAppliedAtOnce() {
        let storage = FakeLanguageStorage()
        let store = LanguageStore(storage: storage)
        XCTAssertEqual(store.language, .english, "English without a saved choice, whatever the iPhone's language")
        XCTAssertEqual(L10n.string("gallery.title"), "Gallery")

        store.choose(.ukrainian)
        XCTAssertEqual(storage.saved, ["uk"], "saved locally")
        XCTAssertEqual(AppLanguage.current, .ukrainian)
        XCTAssertEqual(L10n.string("gallery.title"), "Галерея", "applies at once, without a restart")
        XCTAssertEqual(Bundle.main.localizedString(forKey: "menu.help", value: nil, table: nil), L10n.string("menu.help"))
        XCTAssertNotEqual(L10n.string("menu.help"), "Help", "SwiftUI keys and NSLocalizedString read the same table")
        store.choose(.ukrainian)
        XCTAssertEqual(storage.saved, ["uk"], "choosing the current language writes nothing")

        let relaunched = LanguageStore(storage: storage)
        XCTAssertEqual(relaunched.language, .ukrainian, "the choice survives a relaunch")

        storage.code = nil
        relaunched.reload()
        XCTAssertEqual(relaunched.language, .english, "Reset App Data returns to English")
        XCTAssertEqual(L10n.string("gallery.title"), "Gallery")
        XCTAssertEqual(AppLanguage(code: "fr"), .english, "an unknown code reads as English")
        XCTAssertEqual(AppLanguage.allCases.map(\.nativeName), ["English", "Українська"])
    }

    func testUnitS07A60_pluralsDatesNumbersAndSizesFollowTheChosenLanguage() throws {
        let english = AppLanguage.english.locale(region: "US")
        let ukrainian = AppLanguage.ukrainian.locale(region: "UA")
        XCTAssertEqual(L10n.format("progress.count", 1, locale: english), "1 photo in this view")
        XCTAssertEqual(L10n.format("progress.count", 23, locale: english), "23 photos in this view")

        AppLanguage.current = .ukrainian
        XCTAssertEqual(L10n.format("progress.count", 1, locale: ukrainian), "1 фотографія в цьому перегляді")
        XCTAssertEqual(L10n.format("progress.count", 3, locale: ukrainian), "3 фотографії в цьому перегляді")
        XCTAssertEqual(L10n.format("progress.count", 5, locale: ukrainian), "5 фотографій в цьому перегляді")
        XCTAssertNotEqual(L10n.number(23_117, locale: ukrainian), "23,117", "Ukrainian digit grouping")

        let utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let december = Date(timeIntervalSince1970: 1_796_040_000)
        let ukrainianDate = try XCTUnwrap(ViewerDate.text(for: december, locale: ukrainian, timeZone: utc))
        XCTAssertTrue(ukrainianDate.contains("грудня"), ukrainianDate)
        let englishDate = try XCTUnwrap(ViewerDate.text(for: december, locale: english, timeZone: utc))
        XCTAssertTrue(englishDate.contains("December"), englishDate)

        XCTAssertEqual(ByteText.text(2_500_000, locale: english), "2.5\u{00A0}MB")
        XCTAssertEqual(ByteText.text(2_500_000, locale: ukrainian), "2,5\u{00A0}МБ")
        XCTAssertEqual(ByteText.text(0, locale: english), "0\u{00A0}KB", "S07-A51")
        XCTAssertEqual(ByteText.text(500, locale: english), "1\u{00A0}KB", "under a kilobyte reads as 1 KB")
        XCTAssertEqual(ByteText.text(12_345_678, locale: english), "12.3\u{00A0}MB")
        XCTAssertEqual(ByteText.text(999_999, locale: english), "1\u{00A0}MB", "rounds up into the next unit")
        XCTAssertEqual(ByteText.text(1_500_000_000, locale: ukrainian), "1,5\u{00A0}ГБ")
        XCTAssertEqual(AppLanguage.ukrainian.locale(region: nil).identifier, "uk_UA")
    }

    func testUnitS07A60_version8StoreMigratesAndTheLanguageSurvivesReopenAndReset() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LanguageUnitTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(CoreDataLocalStore.fileName)
        let container = NSPersistentContainer(name: "Direct", managedObjectModel: CoreDataLocalStore.modelVersion8)
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: url)]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        let preferences = NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: container.viewContext)
        preferences.setValue("oldest", forKey: "sort")
        preferences.setValue(false, forKey: "swipeHintText")
        preferences.setValue("previous", forKey: "reviewDirection")
        try container.viewContext.save()
        for store in container.persistentStoreCoordinator.persistentStores {
            try container.persistentStoreCoordinator.remove(store)
        }

        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.status, .loaded)
        XCTAssertEqual(CoreDataLocalStore.modelVersion, "9")
        XCTAssertEqual(store.readState().sort, .oldestFirst, "earlier choices are kept")
        XCTAssertEqual(store.readSwipeHintText(), false, "the hint text choice moved to Help with its value")
        XCTAssertNil(store.readLanguage(), "English until chosen")
        store.saveLanguageCode("uk")
        store.flushWrites()
        XCTAssertEqual(CoreDataLocalStore(directory: directory).readLanguage(), "uk")
        try store.resetAppData()
        XCTAssertNil(CoreDataLocalStore(directory: directory).readLanguage(), "Reset clears the choice")
        XCTAssertNil(
            CoreDataLocalStore.modelVersion8.entitiesByName["Preferences"]?.attributesByName["language"],
            "version 8 is kept as built")
    }

    func testUnitS07A59toA62_profilePaddingHintsInHelpAndPhotoAfterMarking() {
        XCTAssertEqual(ProfileView.rowInsets, EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
        XCTAssertEqual(L10n.string("help.swipeHints"), "Swipe Hints")
        XCTAssertEqual(L10n.string("help.swipeHints.toggle"), "Show hint text")
        XCTAssertEqual(L10n.string("settings.afterMarking"), "Photo After Marking")
        XCTAssertEqual(
            L10n.string("settings.afterMarking.subtitle"), "Choose which photo opens after you mark one for deletion.")
        XCTAssertEqual(AdvanceDirection.allCases.map { L10n.string($0.titleKey) }.sorted(), ["Next Photo", "Previous Photo"])

        AppLanguage.current = .ukrainian
        XCTAssertEqual(L10n.string("help.swipeHints"), "Підказки жестів")
        XCTAssertEqual(L10n.string("help.swipeHints.toggle"), "Показувати текст підказок")
        XCTAssertEqual(L10n.string("settings.afterMarking"), "Фото після позначення")
        XCTAssertEqual(
            L10n.string("settings.afterMarking.subtitle"), "Вибери, яке фото відкриється після позначення на видалення.")

        // The default stays Next Photo and the hint text On (S07-A02, S07-A25).
        let appearance = AppearanceStore(storage: FakeAppearanceStorage(saved: nil))
        XCTAssertTrue(appearance.showsSwipeHintText)
        var fixture = ActionFixture(count: 3)
        fixture.start()
        XCTAssertEqual(fixture.actions.advanceDirection, .next)
    }
}

/// The saved language code (S07-A60), in memory.
final class FakeLanguageStorage: LanguageStoring {
    var code: String?
    private(set) var saved: [String] = []

    func loadLanguage() -> String? { code }
    func saveLanguage(_ code: String) {
        self.code = code
        saved.append(code)
    }
}
