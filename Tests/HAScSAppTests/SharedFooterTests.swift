import AppKit
import SwiftUI
import XCTest
import HAScSCore
import BobukUI
@testable import HAScS

@MainActor final class SharedFooterTests: XCTestCase {
    /// Every mode of the panel: its texts for VoiceOver, its commands, the fixed geometry and the HAScS colors.
    func testPanelFitsSharedHintsAndKeepsCloseActionWithoutActivatingScenes() async throws {
        let numbers = L("1–9 run"), select = "↑↓: \(L("select"))", run = "↵: \(L("run"))", move = L("Shift + arrows move")
        let close = L("Close remote"), settings = L("Home Assistant settings"), reorder = L("Reorder scenes")
        let refresh = L("Refresh"), settingsText = L("Settings…"), cancel = L("Cancel"), done = L("Done")
        let normal = [numbers, select, run, close, settings]
        struct Mode {
            let name: String, state: SceneFocusPreset.State, shows: [String]
            var prepare: (SceneFocusSession) async -> Void = { _ in }
        }
        let modes = [
            Mode(name: "ready", state: .idleFirst, shows: normal + [reorder]),
            Mode(name: "busy", state: .busyOrdinary, shows: normal + [reorder]),
            Mode(name: "activation-error", state: .errorOrdinary, shows: normal + [reorder]),
            Mode(name: "last-request", state: .successFirst, shows: [select, run, close, settings, reorder]) { $0.store.resetTransientState() },
            Mode(name: "reordering", state: .reorderOrdinary, shows: [move, cancel, done, settings]),
            Mode(name: "loading", state: .idleFirst, shows: normal) { $0.store.invalidateConfiguration() },
            Mode(name: "offline", state: .idleFirst, shows: normal + [refresh, settingsText]) {
                $0.transport.listStatus = 500
                await $0.store.refresh()
            },
        ]
        let all = Set(modes.flatMap(\.shows))

        for theme in SceneFocusPreset.Theme.allCases {
            var gearFrame: CGRect?
            for mode in modes {
                let name = "\(mode.name)-\(theme)"
                var commands: [String] = []
                let fixture = try await SceneFocusFixture(SceneFocusPreset(count: .five, state: mode.state, theme: theme),
                    activate: { _ in XCTFail("Must not activate scenes") }, close: { commands.append("close") },
                    refresh: { commands.append("refresh") }, settings: { commands.append("settings") })
                defer { fixture.close() }
                let posts = fixture.session.transport.posts.count
                await mode.prepare(fixture.session)
                fixture.settle()
                let bitmap = try fixture.bitmap(), picture = try ScenePicture(bitmap)
                if let directory = ProcessInfo.processInfo.environment["BOBUKKIT_PREVIEW_DIR"] {
                    let output = URL(fileURLWithPath: directory)
                    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                    try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                        .write(to: output.appendingPathComponent("hascs-\(name).png"))
                }

                XCTAssertEqual(fixture.host.fittingSize, SceneFocusFixture.panelSize, name)
                let elements = Dictionary(SceneTileElement.all(in: fixture.host).filter { all.contains($0.label) }
                    .map { ($0.label, $0) }, uniquingKeysWith: { first, _ in first })
                XCTAssertEqual(Set(elements.keys), Set(mode.shows), name)
                let frames = elements.mapValues(fixture.frame)

                // One footer row between the same margins, and a header of the same height in every mode.
                let footer = frames.values.filter { $0.midY > 461 }.sorted { $0.minX < $1.minX }
                XCTAssertEqual(footer.count, mode.shows.filter { ![settings, reorder, refresh, settingsText].contains($0) }.count, name)
                XCTAssertTrue(footer.allSatisfy { $0.minX >= 24.5 && $0.maxX <= 597.5 && abs($0.midY - 483) <= 1.5 }, "\(name) \(footer)")
                for (left, right) in zip(footer, footer.dropFirst()) { XCTAssertLessThanOrEqual(left.maxX, right.minX, name) }
                XCTAssertEqual(frames[settings], gearFrame ?? frames[settings], name)
                gearFrame = frames[settings]

                if let button = elements[reorder] { XCTAssertEqual(button.isEnabled, mode.name != "busy", name) }
                if let frame = frames[done] {
                    // The brand accent, and a label that can be read on it.
                    let fill = picture.color(CGPoint(x: frame.minX + 6, y: frame.midY))
                    let accent = ScenePicture.Color(r: 179, g: 92, b: 56) // RemoteStyle.accent: 0.70, 0.36, 0.22
                    XCTAssertTrue(fill.isClose(to: accent, 3), "\(name) \(fill)")
                    XCTAssertGreaterThanOrEqual(ScenePicture.Color(r: 255, g: 255, b: 255).contrast(to: fill), 4.5, name)
                }

                for (label, command) in [(close, "close"), (settings, "settings"), (refresh, "refresh"), (settingsText, "settings")] {
                    guard let button = elements[label] else { continue }
                    commands = []
                    button.press()
                    XCTAssertEqual(commands, [command], "\(name) \(label)")
                }
                XCTAssertEqual(fixture.session.transport.posts.count, posts, name)
            }
        }
    }

    /// The buttons of the reorder mode do what the keys do: one starts it, one drops and one keeps the draft.
    func testReorderButtonsStartCancelAndSave() async throws {
        let fixture = try await SceneFocusFixture(SceneFocusPreset(count: .five, state: .idleFirst, theme: .light))
        defer { fixture.close() }
        let store = fixture.store, original = store.slots.map(\.id)
        func press(_ label: String) throws {
            try XCTUnwrap(SceneTileElement.all(in: fixture.host).first { $0.label == label }, label).press()
            fixture.settle()
        }
        for (button, saves) in [(L("Cancel"), false), (L("Done"), true)] {
            try press(L("Reorder scenes"))
            XCTAssertTrue(store.isReordering)
            store.moveScene(original[1], toPosition: 0)
            try press(button)
            XCTAssertFalse(store.isReordering)
            XCTAssertEqual(store.slots.map(\.id), saves ? [1, 0, 2, 3, 4].map { original[$0] } : original)
        }
        XCTAssertEqual(fixture.session.transport.posts.count, 0)
    }
}
