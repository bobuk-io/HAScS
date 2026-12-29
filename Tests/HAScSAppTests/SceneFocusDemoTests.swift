import AppKit
import XCTest
import HAScSCore
@testable import HAScS

/// The demo starts apart from the app. Scripts/check_scene_focus.sh also runs the real program with traps
/// for the Keychain, global hotkeys and the network.
@MainActor final class SceneFocusDemoTests: XCTestCase {
    private final class NormalDelegate: NSObject, NSApplicationDelegate {}

    func testDemoIsChosenBeforeTheNormalDelegateExists() throws {
        var normal = 0
        let make = { (arguments: [String]) in
            try HAScSApp.makeDelegate(arguments: arguments) { normal += 1; return NormalDelegate() }
        }
        XCTAssertTrue(try make([]) is NormalDelegate)
        XCTAssertTrue(try make(["-AppleLanguages", "(ru)"]) is NormalDelegate)
        XCTAssertEqual(normal, 2)
        let demo = try XCTUnwrap(make(["--scene-focus-demo=nine/drop-first/dark"]) as? SceneFocusDemoDelegate)
        XCTAssertEqual(demo.request.preset, SceneFocusPreset(count: .nine, state: .dropFirst, theme: .dark))
        XCTAssertFalse(demo.request.checks)
        XCTAssertTrue(try make(["--scene-focus-demo", "--check"]) is SceneFocusDemoDelegate)
        for wrong in ["--scene-focus-demo=nine", "--scene-focus-demos", "--scene-focus-demo=ten/idle-first/dark"] {
            XCTAssertThrowsError(try make([wrong]), wrong)
        }
        XCTAssertThrowsError(try make(["--scene-focus-demo", "--other"]))
        XCTAssertEqual(normal, 2, "a wrong demo argument never starts the app")
    }

    func testSessionUsesOnlyItsOwnDefaultsCredentialsAndServer() async throws {
        let session = try SceneFocusSession(SceneFocusPreset(count: .five, state: .successFirst, theme: .light))
        await session.prepare()
        XCTAssertEqual(try session.store.configuration.load().baseURL.absoluteString, "https://demo.invalid")
        XCTAssertEqual(session.transport.requests.compactMap { $0.url?.host() }, ["demo.invalid", "demo.invalid"])
        // Everything that the store keeps is in memory: no other defaults know a key of it.
        XCTAssertEqual(Set(session.defaults.all.keys), ["sceneAssignments.v1", "credentials.migrated.v1",
                                                        "identifierMigration.sceneAssignments.v1"])
        XCTAssertTrue(session.defaults.all.keys.allSatisfy { UserDefaults.standard.object(forKey: $0) == nil })
        XCTAssertNil(session.defaults.persistentDomain(forName: IdentifierMigration.legacyBundleID))
        session.end()
    }

    func testEveryPresetHasItsOwnName() {
        XCTAssertEqual(SceneFocusPreset.all.count, 2 * 20 * 2)
        XCTAssertEqual(Set(SceneFocusPreset.all.map(\.fileName)).count, 80)
    }

    /// The demo window: the production panel, its keys and a new start after closing it.
    func testDemoWindowRunsThePresetAndResets() async throws {
        _ = NSApplication.shared
        let delegate = SceneFocusDemoDelegate(request: try SceneFocusDemoRequest(arguments: ["--scene-focus-demo=nine/reorder-ordinary/dark"]))
        let window = delegate.makeWindow()
        window.delegate = nil // closing this one must not quit the tests
        defer { window.close(); delegate.model.end() }
        XCTAssertEqual(window.appearance?.name, .darkAqua)
        delegate.model.reload()
        for _ in 0..<200 where delegate.model.session == nil { try await Task.sleep(for: .milliseconds(5)) }
        let first = try XCTUnwrap(delegate.model.session)
        let order = first.store.slots.map(\.id)
        for _ in 0..<8 { try await Task.sleep(for: .milliseconds(5)); window.contentView?.layoutSubtreeIfNeeded() }
        XCTAssertEqual(window.body.frame.size, SceneFocusDemoView.size)
        XCTAssertEqual(window.body.subviews.first?.fittingSize, SceneFocusDemoView.size)
        if let directory = ProcessInfo.processInfo.environment["BOBUKKIT_PREVIEW_DIR"], let view = window.contentView {
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: directory).appendingPathComponent("hascs-focus-demo.png"))
        }
        first.store.moveSelectedScene(.left)
        XCTAssertNotEqual(first.store.slots.map(\.id), order)
        delegate.model.keys?.close()
        for _ in 0..<200 where delegate.model.session == nil { try await Task.sleep(for: .milliseconds(5)) }
        let second = try XCTUnwrap(delegate.model.session)
        XCTAssertFalse(second === first)
        XCTAssertEqual(second.store.slots.map(\.id), order)
        XCTAssertFalse(window.isVisible)
    }
}
