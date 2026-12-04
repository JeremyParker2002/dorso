import XCTest

@testable import DorsoCore

final class LocalizationTests: XCTestCase {
    func testLocalizableKeysMatchAcrossLocales() throws {
        try assertKeysMatchAcrossLocales(resourceName: "Localizable.strings")
    }

    func testInfoPlistPermissionKeysMatchAcrossLocales() throws {
        try assertKeysMatchAcrossLocales(resourceName: "InfoPlist.strings")
    }

    private func assertKeysMatchAcrossLocales(resourceName: String) throws {
        let bundle = Bundle.module
        let resourceDirectories = try FileManager.default.contentsOfDirectory(
            at: bundle.bundleURL, includingPropertiesForKeys: nil
        )
        let localizableUrls =
            resourceDirectories
            .filter { $0.pathExtension == "lproj" }
            .map { $0.appendingPathComponent(resourceName) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        XCTAssertFalse(localizableUrls.isEmpty, "No \(resourceName) found in bundle")

        let grouped = Dictionary(grouping: localizableUrls) {
            $0.deletingLastPathComponent().lastPathComponent
        }

        guard let baseUrl = grouped["en.lproj"]?.first else {
            XCTFail("Missing en.lproj \(resourceName)")
            return
        }

        let baseKeys = Set(try loadStrings(from: baseUrl).keys)

        for (locale, urls) in grouped {
            guard let url = urls.first else { continue }
            let keys = Set(try loadStrings(from: url).keys)
            XCTAssertEqual(keys, baseKeys, "Localization keys mismatch for \(locale)")
        }
    }

    private func loadStrings(from url: URL) throws -> [String: String] {
        guard let dict = NSDictionary(contentsOf: url) as? [String: String] else {
            throw NSError(
                domain: "LocalizationTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Failed to load \(url.path)"]
            )
        }
        return dict
    }
}
