import XCTest
@testable import SteppeCore

final class StartupLanguageTests: XCTestCase {
    private var docs: URL!

    override func setUpWithError() throws {
        docs = FileManager.default.temporaryDirectory.appendingPathComponent("steppe-lang-\(UUID().uuidString)")
        for name in ["Cossack", "Alex"] {
            try FileManager.default.createDirectory(at: docs.appendingPathComponent("profiles/\(name)"), withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: docs) }

    private func table(_ locale: String) -> String { ".\\data\\locale\\\(locale)\\table.lng" }

    private func resource(_ locale: String, _ font: String, profile: String = "Cossack") -> Data {
        Data([
            "section.begin", "   Name = main", "   ProfileName = \(profile)",
            "   FontsCollectionFileName = .\\data\\hud\\\(font).lib",
            "   LocaleTableFileName = \(table(locale))",
            "   LocaleTableListFileName = .\\data\\locale\\\(locale)\\table.lib",
            "   DisplayMode = dmWindowFullScreen", "section.end", "",
        ].joined(separator: "\r\n").utf8)
    }

    /// 0xD0 and 0xFE are Turkish letters in the game's ANSI files and invalid UTF-8.
    private func profile(_ locale: String) -> Data {
        Data("section.begin\r\n   name = ".utf8) + Data([0xD0, 0xFE]) + Data("\r\n   lang = \(table(locale))\r\n   langs = 1\r\nsection.end\r\n".utf8)
    }

    private func write(_ data: Data, _ path: String) throws { try data.write(to: docs.appendingPathComponent(path)) }
    private func read(_ path: String) throws -> Data { try Data(contentsOf: docs.appendingPathComponent(path)) }

    func testLanguagesWithTheirOwnFontStartWithTheSafeFont() throws {
        for (locale, font) in [("tu", "font1254"), ("uk", "font1251"), ("ru", "font1251"), ("pl", "font1250"), ("cs", "font1250")] {
            try write(resource(locale, font), "resource.lib")
            try write(profile(locale), "profiles/Cossack/profile.dat")
            try write(profile(locale), "profiles/Alex/profile.dat")

            XCTAssertTrue(try StartupLanguage.prepare(documentsGameDir: docs))
            XCTAssertEqual(try read("resource.lib"), resource(locale, "font1252"), "\(locale): only the font may change")
            XCTAssertEqual(try read("profiles/Cossack/profile.dat"), profile("en"), "\(locale): makes the game load its own font after starting")
            XCTAssertEqual(try read("profiles/Alex/profile.dat"), profile(locale), "an inactive profile must not be touched")
            XCTAssertFalse(try StartupLanguage.prepare(documentsGameDir: docs))
        }
    }

    /// The game corrects the profile during a start but leaves `resource.lib` alone.
    func testEveryLaterLaunchAsksTheGameForItsFontAgain() throws {
        try write(resource("tu", "font1252"), "resource.lib")
        try write(profile("tu"), "profiles/Cossack/profile.dat")
        XCTAssertTrue(try StartupLanguage.prepare(documentsGameDir: docs))
        XCTAssertEqual(try read("profiles/Cossack/profile.dat"), profile("en"))
        XCTAssertEqual(try read("resource.lib"), resource("tu", "font1252"))
    }

    func testOtherLanguagesAreLeftAlone() throws {
        for (locale, font) in [("en", "font"), ("en", "font1254"), ("de", "font1252"), ("po", "font1252")] {
            try write(resource(locale, font), "resource.lib")
            try write(profile("tu"), "profiles/Cossack/profile.dat")
            XCTAssertFalse(try StartupLanguage.prepare(documentsGameDir: docs))
            XCTAssertEqual(try read("resource.lib"), resource(locale, font))
            XCTAssertEqual(try read("profiles/Cossack/profile.dat"), profile("tu"))
        }
    }

    func testMissingOrUnusableFilesAreNotAnError() throws {
        XCTAssertFalse(try StartupLanguage.prepare(documentsGameDir: docs), "a fresh install has no resource.lib")
        try write(Data("section.begin\r\nsection.end\r\n".utf8), "resource.lib")
        XCTAssertFalse(try StartupLanguage.prepare(documentsGameDir: docs))

        try write(profile("tu"), "profile.dat")
        try write(resource("tu", "font1254", profile: "..\\.."), "resource.lib")
        XCTAssertTrue(try StartupLanguage.prepare(documentsGameDir: docs))
        try write(resource("tu", "font1254", profile: ".."), "resource.lib")
        XCTAssertTrue(try StartupLanguage.prepare(documentsGameDir: docs))
        XCTAssertEqual(try read("profile.dat"), profile("tu"), "a profile name must not lead outside the profiles folder")
    }
}
