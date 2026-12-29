import BobukCore
import Foundation
import XCTest
@testable import HAScSCore

/// The choice of the language and the lookup itself are tested in BobukKit.
final class LocalizationTests: XCTestCase {
    private let speeches = ["en", "uk", "ru"].map { Speech($0, bundle: L10n.bundle) }

    /// Every `L("…")` of the code, the same keys and values in every language.
    func testAllLanguagesContainTheSameStringsAndPlaceholders() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let end = await ChildProcess.run(ChildProcessRequest(
            executable: "/usr/bin/python3", arguments: [root.path + "/Scripts/release/localize.py", "--check"],
            environment: ["PATH": "/usr/bin:/bin", "PYTHONDONTWRITEBYTECODE": "1"], workingDirectory: root.path, timeLimit: 30))
        XCTAssertEqual(end.end, .exited(0), String(decoding: end.stdout, as: UTF8.self))
        for speech in speeches.dropFirst() {
            for (key, value) in speech.table { XCTAssertFalse(value.isEmpty, "Empty translation: \(speech.code) / \(key)") }
        }
    }

    func testTranslatedTitlesAndErrors() {
        XCTAssertEqual(speeches.map { $0.say("Home scenes") }, ["Home scenes", "Сцени дому", "Сцены дома"])
        let unauthorized = speeches.map { $0.say("Home Assistant rejected the token. Check the access token in Settings.") }
        XCTAssertEqual(Set(unauthorized).count, 3)
        XCTAssertFalse(unauthorized.contains { $0.contains(".env") })
    }

    func testPanelHintAsksForANumber() {
        XCTAssertEqual(speeches.map { $0.say("Choose a scene or press a number") },
                       ["Choose a scene or press a number", "Виберіть сцену або натисніть номер", "Выберите сцену или нажмите номер"])
    }

    /// What VoiceOver says about a tile, its actions and the confirmation of a request.
    func testSpokenTileTextsKeepTheirMeaning() {
        XCTAssertEqual(speeches.map { $0.say("\("Sleep"), scene \(3)") }.map { $0.contains("Sleep") && $0.contains("3") }, [true, true, true])
        let unavailable = speeches.map { $0.say("\("Sleep"), scene \(3), unavailable") }
        // The Ukrainian and the Russian word are the same.
        XCTAssertEqual(unavailable, ["Sleep, scene 3, unavailable", "Sleep, сцена 3, недоступна", "Sleep, сцена 3, недоступна"])
        for (speech, text) in zip(speeches, unavailable) {
            XCTAssertTrue(text.hasPrefix(speech.say("\("Sleep"), scene \(3)") + ", "), text)
        }
        for key: Phrase in ["Move earlier", "Move later", "Activation request sent", "Select to move with Shift and arrow keys"] {
            let texts = speeches.map { $0.say(key) }
            XCTAssertFalse(texts.dropFirst().contains(texts[0]), "\(texts)")
        }
    }

    func testSceneCountPluralForms() {
        let expected = [["1 scene", "2 scenes", "5 scenes", "11 scenes", "21 scenes"],
                        ["1 сцена", "2 сцени", "5 сцен", "11 сцен", "21 сцена"],
                        ["1 сцена", "2 сцены", "5 сцен", "11 сцен", "21 сцена"]]
        XCTAssertEqual(speeches.map { speech in [1, 2, 5, 11, 21].map { speech.say($0, "%@ scene|%@ scenes") } }, expected)
    }

    func testLanguagePreferenceDoesNotTouchCredentials() throws {
        let suite = "io.bobuk.HAScS.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "credentials.migrated.v1")
        InterfaceLanguage.uk.save(in: defaults)
        XCTAssertEqual(InterfaceLanguage.selected(in: defaults), .uk)
        XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), ["uk"])
        InterfaceLanguage.system.save(in: defaults)
        XCTAssertEqual(InterfaceLanguage.selected(in: defaults), .system)
        XCTAssertNil(defaults.persistentDomain(forName: suite)?["AppleLanguages"])
        XCTAssertTrue(defaults.bool(forKey: "credentials.migrated.v1"))
    }
}
