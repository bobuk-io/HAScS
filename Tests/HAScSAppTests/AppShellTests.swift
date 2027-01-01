import AppKit
import SwiftUI
import XCTest
import BobukCore
import BobukUI
import HAScSCore
@testable import HAScS

private final class NoCredentials: CredentialStorage {
    func read() throws -> Configuration? { nil }
    func save(_ configuration: Configuration) throws { XCTFail("Must not save credentials") }
}

/// Records paste without reading the user's pasteboard.
private final class PasteRecorder: NSTextView {
    var pastes = 0
    override func paste(_ sender: Any?) { pastes += 1 }
}

@MainActor final class AppShellTests: XCTestCase {
    func testSceneKeysMatchThePhysicalDigitMapOfEarlierVersions() {
        // The hand-written map before BobukKit: top-row and keypad 1–9; 0 runs nothing.
        let previous: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9,
                                       83: 1, 84: 2, 85: 3, 86: 4, 87: 5, 88: 6, 89: 7, 91: 8, 92: 9]
        for code in UInt16(0)...UInt16(255) {
            XCTAssertEqual(SceneKeys.number(forKeyCode: code), previous[code], "key code \(code)")
        }
        XCTAssertEqual(VirtualKey.comma, 43) // ⌘, opens Settings by the physical key.
    }

    func testScenePanelKeepsItsWindowBehavior() {
        let panel = AppDelegate.makeScenePanel()
        defer { panel.close() }
        XCTAssertEqual(panel.kind, .floating)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertTrue(panel.canBecomeMain)
        XCTAssertEqual(panel.level, .floating)
        XCTAssertTrue(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]))
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.isReleasedWhenClosed)
        XCTAssertTrue(panel.dismissesOnResignKey)
        XCTAssertTrue(panel.dismissesOnEscape)
        XCTAssertTrue(panel.dismissesOnCommandW)
        XCTAssertEqual(panel.frame.size, NSSize(width: 622, height: 505))
        XCTAssertFalse(panel.isVisible)
    }

    func testSettingsWindowIsAFixedChromeWindowSizedForTheForm() {
        let window = AppDelegate.makeSettingsWindow()
        defer { window.close() }
        XCTAssertFalse(window.styleMask.contains(.resizable))
        XCTAssertTrue(window.closesOnCommandW)
        XCTAssertFalse(window.title.isEmpty)
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(window.body.frame.width, 540, accuracy: 0.5)
        XCTAssertEqual(window.body.frame.height, 485, accuracy: 0.5)
        XCTAssertFalse(window.isVisible)
    }

    private func command(_ characters: String, keyCode: UInt16, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                       windowNumber: window.windowNumber, context: nil, characters: characters,
                                       charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode))
    }

    private func textFields(in view: NSView) -> [NSTextField] {
        view.subviews.flatMap { subview -> [NSTextField] in
            let own = (subview as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? []
            return own + textFields(in: subview)
        }
    }

    /// The app has no main menu, so ⌘V/⌘A in the URL and token fields rely on ChromeWindow.
    func testSettingsFieldsReceiveEditCommandsWithoutAnEditMenu() throws {
        _ = NSApplication.shared
        let suite = "io.bobuk.HAScS.settings.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let repository = ConfigurationRepository(storage: NoCredentials(), defaults: defaults) { throw ConfigurationError.notFound }
        let window = AppDelegate.makeSettingsWindow()
        defer { window.close() }
        window.setContent(SettingsView(repository: repository, onSaved: {}, onCancel: {}))
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertTrue(window.routesEditCommands)

        // ⌘A selects the server URL in the real SwiftUI field.
        let field = try XCTUnwrap(textFields(in: window.body).first { !($0 is NSSecureTextField) })
        field.stringValue = "https://ha.example"
        XCTAssertTrue(window.makeFirstResponder(field))
        XCTAssertTrue(window.performKeyEquivalent(with: try command("a", keyCode: 0, in: window)))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 18))

        // ⌘V, also typed as ⌘М on a Cyrillic layout, pastes into the focused field.
        let recorder = PasteRecorder(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
        window.body.addSubview(recorder)
        XCTAssertTrue(window.makeFirstResponder(recorder))
        XCTAssertTrue(window.performKeyEquivalent(with: try command("v", keyCode: 9, in: window)))
        XCTAssertTrue(window.performKeyEquivalent(with: try command("м", keyCode: 9, in: window)))
        XCTAssertEqual(recorder.pastes, 2)
        XCTAssertFalse(window.isVisible)
    }

    // MARK: Key commands. The events go straight to the commands of the real delegate, never to the session.

    private let arrows: [SceneGridDirection: UInt16] = [.left: 123, .right: 124, .down: 125, .up: 126]
    private let returnKey: UInt16 = 36, keypadEnter: UInt16 = 76, escape: UInt16 = 53

    private func key(_ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = [], repeats: Bool = false) throws -> NSEvent {
        // A real arrow key also has these two flags.
        let flags = arrows.values.contains(keyCode) ? modifiers.union([.function, .numericPad]) : modifiers
        return try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                              context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: repeats,
                                              keyCode: keyCode))
    }

    private func withDelegate(_ state: SceneFocusPreset.State, _ body: (AppDelegate, SceneFocusSession) async throws -> Void) async throws {
        _ = NSApplication.shared
        let session = try SceneFocusSession(SceneFocusPreset(count: .nine, state: state, theme: .light))
        defer { session.end() }
        let delegate = AppDelegate(store: session.store)
        delegate.configurePanel()
        defer { delegate.panel.close() }
        await session.prepare()
        try await body(delegate, session)
        XCTAssertFalse(delegate.panel.isVisible)
    }

    /// Until the started activation is over, and a bit longer for one that must not come.
    private func finishActivation(_ session: SceneFocusSession) async throws {
        for _ in 0..<20 { await Task.yield() }
        for _ in 0..<200 where session.store.isActivating { try await Task.sleep(for: .milliseconds(5)) }
    }

    private func sentIDs(_ session: SceneFocusSession) throws -> [String] {
        try session.transport.posts.map { post in
            XCTAssertEqual(post.httpMethod, "POST")
            XCTAssertEqual(post.url?.absoluteString, "https://demo.invalid/api/services/scene/turn_on")
            return try XCTUnwrap(JSONDecoder().decode([String: String].self, from: XCTUnwrap(post.httpBody))["entity_id"])
        }
    }

    func testEachDigitKeySendsOneRequestForItsScene() async throws {
        try await withDelegate(.idleFirst) { delegate, session in
            let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 83, 84, 85, 86, 87, 88, 89, 91, 92]
            for code in digits {
                XCTAssertTrue(delegate.keys.handle(try key(code)))
                try await finishActivation(session)
            }
            let ids = session.store.slots.map(\.id)
            XCTAssertEqual(try sentIDs(session), ids + ids)
            XCTAssertEqual(session.store.selectedNumber, 9)
            // 0, a held key and a shortcut are not scene commands.
            XCTAssertFalse(delegate.keys.handle(try key(29)))
            XCTAssertFalse(delegate.keys.handle(try key(18, repeats: true)))
            for modifier in [NSEvent.ModifierFlags.command, .control, .option] { XCTAssertFalse(delegate.keys.handle(try key(18, modifier))) }
            try await finishActivation(session)
            XCTAssertEqual(session.transport.posts.count, 18)
        }
    }

    func testArrowsSelectAndReturnSendsTheSelectedScene() async throws {
        for enter in [returnKey, keypadEnter] {
            try await withDelegate(.idleFirst) { delegate, session in
                // Column three through the short last row and back.
                for (direction, expected) in [(SceneGridDirection.right, 2), (.down, 5), (.down, 8), (.down, 9), (.up, 8), (.left, 7)] {
                    XCTAssertTrue(delegate.keys.handle(try key(XCTUnwrap(arrows[direction]))))
                    XCTAssertEqual(session.store.selectedNumber, expected)
                }
                try await finishActivation(session)
                XCTAssertEqual(session.transport.posts.count, 0)
                XCTAssertTrue(delegate.keys.handle(try key(enter)))
                try await finishActivation(session)
                XCTAssertEqual(try sentIDs(session), [session.store.slots[6].id])
                XCTAssertEqual(session.store.selectedNumber, 7)
            }
        }
    }

    func testUnavailableSceneIsSkippedAndItsKeySendsNothing() async throws {
        try await withDelegate(.unavailableOrdinary) { delegate, session in
            XCTAssertTrue(delegate.keys.handle(try key(21))) // 4
            XCTAssertTrue(delegate.keys.handle(try key(XCTUnwrap(arrows[.down])))) // 3
            XCTAssertTrue(delegate.keys.handle(try key(XCTUnwrap(arrows[.right])))) // over 4 to 5
            XCTAssertEqual(session.store.selectedNumber, 5)
            try await finishActivation(session)
            XCTAssertEqual(session.transport.posts.count, 0)
        }
    }

    func testReorderKeysMoveSaveAndCancelWithoutRequests() async throws {
        for saves in [true, false] {
            try await withDelegate(.reorderUnavailableOrdinary) { delegate, session in
                let store = session.store, original = store.slots.map(\.id)
                // The footer of this mode fits into the fixed panel.
                XCTAssertEqual(delegate.panel.contentView?.fittingSize, NSSize(width: 622, height: 505))
                let saved = session.defaults.dictionary(forKey: "sceneAssignments.v1") as? [String: Int]
                XCTAssertTrue(delegate.keys.handle(try key(18))) // a digit does nothing here
                XCTAssertEqual(store.selectedNumber, 4)
                XCTAssertTrue(delegate.keys.handle(try key(XCTUnwrap(arrows[.left]), .shift)))
                XCTAssertEqual(store.slots.map(\.id), [0, 1, 3, 2, 4, 5, 6, 7, 8].map { original[$0] })
                XCTAssertEqual(store.selectedNumber, 3)
                XCTAssertTrue(delegate.keys.handle(try key(XCTUnwrap(arrows[.right])))) // only the selection
                XCTAssertEqual(store.selectedNumber, 4)
                XCTAssertEqual(session.defaults.dictionary(forKey: "sceneAssignments.v1") as? [String: Int], saved)
                XCTAssertTrue(delegate.keys.handle(try key(saves ? returnKey : escape)))
                XCTAssertFalse(store.isReordering)
                let now = session.defaults.dictionary(forKey: "sceneAssignments.v1") as? [String: Int]
                if saves {
                    XCTAssertEqual(now?[original[3]], 3)
                    XCTAssertEqual(now?[original[2]], 4)
                } else {
                    XCTAssertEqual(store.slots.map(\.id), original)
                    XCTAssertEqual(now, saved)
                }
                try await finishActivation(session)
                XCTAssertEqual(session.transport.posts.count, 0)
            }
        }
    }

    /// Focus loss, ⌘W and the close button end in the dismissal of the panel, which discards the draft.
    func testClosingThePanelCancelsReordering() async throws {
        try await withDelegate(.reorderOrdinary) { delegate, session in
            let original = session.store.slots.map(\.id)
            XCTAssertTrue(delegate.keys.handle(try key(XCTUnwrap(arrows[.up]), .shift)))
            XCTAssertNotEqual(session.store.slots.map(\.id), original)
            delegate.panel.dismiss(.resignedKey)
            XCTAssertFalse(session.store.isReordering)
            XCTAssertEqual(session.store.slots.map(\.id), original)
            XCTAssertEqual(session.transport.posts.count, 0)
        }
    }

    func testEscapeClosesAndCommandCommaOpensSettings() async throws {
        try await withDelegate(.idleFirst) { _, session in
            var commands: [String] = []
            let keys = ScenePanelKeys(store: session.store, activate: { commands.append("activate \($0)") },
                                      close: { commands.append("close") }, openSettings: { commands.append("settings") })
            XCTAssertTrue(keys.handle(try key(escape)))
            XCTAssertTrue(keys.handle(try key(43, .command)))
            XCTAssertFalse(keys.handle(try key(13, .command))) // ⌘W is the panel's
            XCTAssertEqual(commands, ["close", "settings"])
        }
    }
}
