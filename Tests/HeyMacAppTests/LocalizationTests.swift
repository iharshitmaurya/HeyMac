import Foundation
import Testing

struct LocalizationTests {
    private func resource(_ locale: String, _ name: String) throws -> Data {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: root.appendingPathComponent("packaging/\(locale).lproj/\(name)"))
    }

    private func placeholders(_ text: String) -> [String] {
        text.matches(of: #/%(?:[0-9]+\$)?(?:@|l{0,2}d)/#).map { String($0.output) }
    }

    @Test(arguments: ["ru", "zh-Hans"])
    func translatedCatalogMatchesEnglish(locale: String) throws {
        for name in ["Localizable.strings", "InfoPlist.strings"] {
            let decoder = PropertyListDecoder()
            let english = try decoder.decode([String: String].self, from: resource("en", name))
            let translated = try decoder.decode([String: String].self, from: resource(locale, name))
            #expect(Set(english.keys) == Set(translated.keys))
            for (key, value) in translated {
                #expect(!value.isEmpty)
                #expect(placeholders(key) == placeholders(value), "Format mismatch for \(key)")
            }
        }
    }

    @Test(arguments: ["ru", "zh-Hans"])
    func pluralRulesPreserveCountsAndProgress(locale: String) throws {
        func counts(_ locale: String) throws -> [String: [String: String]] {
            let plist = try PropertyListSerialization.propertyList(
                from: resource(locale, "Localizable.stringsdict"), format: nil)
            let entries = try #require(plist as? [String: [String: Any]])
            return try entries.mapValues { entry in
                #expect(entry["NSStringLocalizedFormatKey"] as? String == "%#@count@")
                return try #require(entry["count"] as? [String: String])
            }
        }
        let english = try counts("en")
        let translated = try counts(locale)
        let categories = locale == "ru" ? ["one", "few", "many", "other"] : ["other"]
        #expect(Set(english.keys) == Set(translated.keys))
        for (key, forms) in translated {
            let expected = try #require(english[key]?["other"])
            for category in categories {
                let text = try #require(forms[category])
                #expect(placeholders(text) == placeholders(expected), "Missing count in \(key) / \(category)")
            }
        }
    }
}
