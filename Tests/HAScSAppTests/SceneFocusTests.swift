import AppKit
import CryptoKit
import SwiftUI
import XCTest
import BobukUI
import HAScSCore
@testable import HAScS

/// The keyboard selection as it is drawn by the production panel.
@MainActor final class SceneFocusTests: XCTestCase {
    private typealias Preset = SceneFocusPreset

    private func presets(_ states: Preset.State...) -> [Preset] { Preset.all.filter { states.contains($0.state) } }

    private func withFixture(_ preset: Preset, unavailable: Set<Int>? = nil,
                             _ body: (SceneFocusFixture, ScenePicture) throws -> Void) async throws {
        let fixture = try await SceneFocusFixture(preset, unavailable: unavailable)
        defer { fixture.close() }
        try body(fixture, try fixture.picture())
    }

    // The whole matrix, in four parts that Scripts/check_scene_focus.sh runs at the same time.
    func testMatrixFiveLight() async throws { try await checkMatrix(.five, .light) }
    func testMatrixFiveDark() async throws { try await checkMatrix(.five, .dark) }
    func testMatrixNineLight() async throws { try await checkMatrix(.nine, .light) }
    func testMatrixNineDark() async throws { try await checkMatrix(.nine, .dark) }

    /// The state, the grid, one outline on the selected tile and the drop target of each preset.
    /// With HASCS_FOCUS_DIR it also writes the pictures and their part of the manifest.
    private func checkMatrix(_ count: Preset.Count, _ theme: Preset.Theme) async throws {
        let output = ProcessInfo.processInfo.environment["HASCS_FOCUS_DIR"].map { URL(fileURLWithPath: $0) }
        var manifest: [[String: Any]] = []
        for state in Preset.State.allCases {
            let preset = Preset(count: count, state: state, theme: theme)
            let fixture = try await SceneFocusFixture(preset)
            defer { fixture.close() }
            let bitmap = try fixture.bitmap(), picture = try ScenePicture(bitmap)
            try assertState(of: fixture)
            let tiles = try fixture.tiles()
            try assertGrid(of: fixture, tiles)
            XCTAssertEqual(tiles.filter(\.isSelected).compactMap(\.number), [preset.selectedNumber], "\(preset)")
            // The confirmation covers the grid; testSuccessLeavesTheOutlineOnTheSentScene looks under it.
            if preset.activation != .success {
                XCTAssertEqual(try fixture.focusedNumbers(in: picture, of: tiles), [preset.selectedNumber], "\(preset)")
                let targets = tiles.filter { picture.hasDropOutline(in: fixture.frame($0)) }.compactMap(\.number)
                XCTAssertEqual(targets, preset.dropTargetNumber.map { [$0] } ?? [], "\(preset)")
            }
            if let output { manifest += try write(bitmap, of: preset, to: output) }
        }
        XCTAssertEqual(Preset.State.allCases.count, 20)
        if let output {
            let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: output.appendingPathComponent("part-\(count.rawValue)-\(theme.rawValue).json"))
        }
    }

    private func assertState(of fixture: SceneFocusFixture) throws {
        let store = fixture.store, preset = fixture.preset
        XCTAssertEqual(store.status, .ready, "\(preset)")
        XCTAssertEqual(store.slots.count, preset.count.number, "\(preset)")
        XCTAssertEqual(store.selectedNumber, preset.selectedNumber, "\(preset)")
        XCTAssertEqual(store.isReordering, preset.reorders, "\(preset)")
        XCTAssertEqual(store.isActivating, preset.activation == .never, "\(preset)")
        XCTAssertEqual(store.successName != nil, preset.activation == .success, "\(preset)")
        XCTAssertEqual(store.activationError != nil, preset.activation == .serverError, "\(preset)")
        XCTAssertEqual(Set(store.slots.filter { !$0.scene.isAvailable }.map(\.number)), preset.unavailable, "\(preset)")
        XCTAssertEqual(fixture.session.transport.posts.count, preset.activation == nil ? 0 : 1, "\(preset)")
    }

    /// The sizes and the distances of all tiles, wherever the grid is scrolled: three equal columns, the
    /// first tile over two of them. A mouse gives the scroll view a scroller that takes 17 points.
    private func assertGrid(of fixture: SceneFocusFixture, _ tiles: [SceneTileElement]) throws {
        let frames = tiles.map(fixture.frame)
        XCTAssertEqual(frames.count, fixture.preset.count.number, "\(fixture.preset)")
        let width = try XCTUnwrap(fixture.scrollView?.documentView?.frame.width), gap = SceneFocusFixture.gap
        XCTAssertTrue(width == 572 || (fixture.preset.count == .nine && (550..<572).contains(width)), "\(width)")
        let column = (width - 2 * gap) / 3
        guard let first = frames.first else { return }
        XCTAssertEqual(first.minX, 25, accuracy: 0.5)
        XCTAssertEqual(first.width, 2 * column + gap, accuracy: 1, "\(fixture.preset)")
        for (index, frame) in frames.enumerated() {
            let name = "\(fixture.preset) tile \(index + 1)"
            if index > 0 { XCTAssertEqual(frame.width, column, accuracy: 1, name) }
            XCTAssertEqual(frame.height, SceneFocusFixture.tileHeight, accuracy: 0.5, name)
            let x = index == 0 ? 0 : index == 1 ? 2 : (index - 2) % 3, y = index < 2 ? 0 : (index - 2) / 3 + 1
            XCTAssertEqual(frame.minX - first.minX, CGFloat(x) * (column + gap), accuracy: 1, name)
            XCTAssertEqual(frame.minY - first.minY, CGFloat(y) * (SceneFocusFixture.tileHeight + gap), accuracy: 0.5, name)
        }
    }

    private func write(_ bitmap: NSBitmapImageRep, of preset: Preset, to output: URL) throws -> [[String: Any]] {
        let gray = try XCTUnwrap(bitmap.converting(to: .genericGray, renderingIntent: .perceptual))
        return try [("color", bitmap), ("gray", gray)].map { variant, rep in
            let name = "\(preset.fileName)_\(variant).png"
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try png.write(to: output.appendingPathComponent(name))
            return ["file": name, "count": preset.count.rawValue, "state": preset.state.rawValue, "theme": preset.theme.rawValue,
                    "variant": variant, "width": rep.pixelsWide, "height": rep.pixelsHigh, "selected": preset.selectedNumber,
                    "sha256": SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()]
        }
    }

    /// Fails when the tile stops using BobukKit's row, or when the outline is not the one that it draws.
    func testOutlineIsTheSharedComponent() async throws {
        XCTAssertTrue(String(reflecting: SceneFocusIndicator.Body.self).contains("BobukUI.PickerRow"))
        XCTAssertTrue(String(reflecting: SceneTile.Body.self).contains("SceneFocusIndicator"))
        for theme in Preset.Theme.allCases {
            var pictures: [ScenePicture] = [], frame = CGRect.zero
            for state in [Preset.State.idleFirst, .idleOrdinary] {
                try await withFixture(Preset(count: .five, state: state, theme: theme)) { fixture, picture in
                    pictures.append(picture)
                    frame = fixture.frame(try fixture.tile(4))
                }
            }
            let kit = try kitOutline(size: frame.size)
            var changed = 0
            for x in stride(from: 0.25, to: frame.width, by: 0.5) {
                for y in stride(from: 0.25, to: frame.height, by: 0.5) {
                    let point = CGPoint(x: frame.minX + x, y: frame.minY + y)
                    let differs = !pictures[0].color(point).isClose(to: pictures[1].color(point), 24)
                    let drawn = kit.contrast(at: CGPoint(x: x, y: y))
                    if differs { changed += 1 }
                    // The antialiased corner pixels between the two limits may be either.
                    if differs { XCTAssertGreaterThan(drawn, 0.02, "\(theme) \(x) \(y)") }
                    if drawn > 0.5 { XCTAssertTrue(differs, "\(theme) \(x) \(y)") }
                }
            }
            XCTAssertGreaterThan(changed, 1_000)
        }
    }

    private struct KitOutline {
        let picture: ScenePicture
        let empty: ScenePicture.Color
        func contrast(at point: CGPoint) -> Double {
            let color = picture.color(point)
            return Double(max(abs(color.r - empty.r), abs(color.g - empty.g), abs(color.b - empty.b))) / 255
        }
    }

    /// The outline of the kit alone, black on white, at the place where a tile has it.
    private func kitOutline(size: NSSize) throws -> KitOutline {
        var palette = RemoteStyle.palette
        palette.text = .black
        let row = PickerRow(selected: false, focused: true, palette: palette) { Color.clear }
            .padding(11 - PickerMetrics.rowRadius).frame(width: size.width, height: size.height).background(.white)
        let host = NSHostingView(rootView: row)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let scale = SceneFocusFixture.scale
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                                                 pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: Int(size.width) * scale * 4, bitsPerPixel: 32))
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        let picture = try ScenePicture(rep)
        return KitOutline(picture: picture, empty: picture.color(CGPoint(x: size.width / 2, y: size.height / 2)))
    }

    func testFeaturedFillDoesNotDependOnTheSelection() async throws {
        for theme in Preset.Theme.allCases {
            var fills: [[ScenePicture.Color]] = []
            for state in [Preset.State.idleFirst, .idleOrdinary] {
                try await withFixture(Preset(count: .five, state: state, theme: theme)) { fixture, picture in
                    let frame = fixture.frame(try fixture.tile(1))
                    fills.append(try [0.5, 3, 10].flatMap { try XCTUnwrap(picture.colors(of: frame, inset: $0)) })
                }
            }
            XCTAssertEqual(fills[0], fills[1], "\(theme): only the outline may differ")
        }
    }

    func testHoverChangesTheOtherTileButMovesNoOutline() async throws {
        for (still, hovered) in [(Preset.State.idleFirst, Preset.State.hoverFirst), (.idleOrdinary, .hoverOrdinary)] {
            for count in Preset.Count.allCases {
                for theme in Preset.Theme.allCases {
                    let preset = Preset(count: count, state: hovered, theme: theme)
                    let number = try XCTUnwrap(preset.hoveredNumber)
                    var fills: [ScenePicture.Color] = [], outlines: [[Int]] = []
                    for state in [still, hovered] {
                        try await withFixture(Preset(count: count, state: state, theme: theme)) { fixture, picture in
                            let frame = fixture.frame(try fixture.tile(number))
                            fills.append(picture.color(CGPoint(x: frame.midX, y: frame.minY + 12)))
                            outlines.append(try fixture.focusedNumbers(in: picture))
                        }
                    }
                    XCTAssertNotEqual(fills[0], fills[1], "\(preset): the hover is drawn")
                    XCTAssertEqual(outlines[0], outlines[1], "\(preset)")
                }
            }
        }
    }

    func testNoOutlineWithoutASelection() async throws {
        for preset in presets(.idleFirst) {
            try await withFixture(preset, unavailable: Set(1...9)) { fixture, picture in
                XCTAssertNil(fixture.store.selectedNumber)
                XCTAssertEqual(try fixture.focusedNumbers(in: picture), [])
                XCTAssertFalse(try fixture.tiles().contains(where: \.isSelected))
            }
        }
    }

    /// One panel through the feedback of an activation that the person started on another tile.
    func testActivationFeedbackKeepsTheOutline() async throws {
        for state in [Preset.State.busyFirst, .busyOrdinary, .errorFirst, .errorOrdinary] {
            let preset = Preset(count: .nine, state: state, theme: .light)
            try await withFixture(preset) { fixture, picture in
                XCTAssertEqual(try fixture.focusedNumbers(in: picture), [preset.selectedNumber])
                fixture.store.moveSelection(.right)
                fixture.settle()
                let moved = fixture.store.isActivating ? preset.selectedNumber : preset.selectedNumber + 1
                XCTAssertEqual(try fixture.focusedNumbers(in: fixture.picture()), [moved], "\(preset)")
            }
        }
    }

    func testSuccessLeavesTheOutlineOnTheSentScene() async throws {
        try await withFixture(Preset(count: .five, state: .successOrdinary, theme: .light)) { fixture, _ in
            fixture.store.resetTransientState()
            fixture.settle()
            XCTAssertEqual(try fixture.focusedNumbers(in: fixture.picture()), [4])
        }
    }

    /// Without a key press: the panel opens with the only scene that can run.
    func testFirstSelectionBelowTheVisibleRowsIsShown() async throws {
        try await withFixture(Preset(count: .nine, state: .idleFirst, theme: .dark), unavailable: Set(1...8)) { fixture, picture in
            XCTAssertEqual(fixture.store.selectedNumber, 9)
            XCTAssertEqual(try fixture.focusedNumbers(in: picture), [9])
        }
    }

    func testArrowsScrollUntilTileNineIsWhollyVisible() async throws {
        try await withFixture(Preset(count: .nine, state: .idleFirst, theme: .light)) { fixture, picture in
            let start = fixture.frame(try fixture.tile(1)).minY
            XCTAssertFalse(picture.hasFocusOutline(in: fixture.frame(try fixture.tile(9))))
            for _ in 0..<3 { fixture.store.moveSelection(.down) }
            fixture.settle()
            XCTAssertEqual(fixture.store.selectedNumber, 9)
            XCTAssertLessThan(fixture.frame(try fixture.tile(1)).minY, start)
            XCTAssertEqual(try fixture.focusedNumbers(in: fixture.picture()), [9])
            for _ in 0..<3 { fixture.store.moveSelection(.up) }
            fixture.settle()
            XCTAssertEqual(try fixture.focusedNumbers(in: fixture.picture()), [1])
            XCTAssertEqual(fixture.session.transport.posts.count, 0)
        }
    }
}
