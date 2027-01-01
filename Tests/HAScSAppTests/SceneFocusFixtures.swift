import AppKit
import SwiftUI
import XCTest
import HAScSCore
@testable import HAScS

/// The production panel on the made-up data of a preset, in a window that is never shown.
@MainActor
final class SceneFocusFixture {
    nonisolated static let scale = 2
    static let panelSize = NSSize(width: 622, height: 505)
    static let tileHeight: CGFloat = 120
    static let gap: CGFloat = 10

    let preset: SceneFocusPreset
    let session: SceneFocusSession
    let window: NSWindow
    let host: NSView
    var store: SceneStore { session.store }

    init(_ preset: SceneFocusPreset, unavailable: Set<Int>? = nil,
         activate: ((Int) -> Void)? = nil, close: @escaping () -> Void = {}, refresh: (() -> Void)? = nil,
         settings: @escaping () -> Void = {}) async throws {
        // As with a running assistive program: the scroll view then also lists its tiles. Only in this process.
        // AppKit has only the old informal method for it, which Swift marks as deprecated.
        NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        self.preset = preset
        session = try SceneFocusSession(preset, unavailable: unavailable)
        let root = session.view(activate: activate, close: close, refresh: refresh, settings: settings).environment(\.accessibilityEnabled, true)
        host = NSHostingView(rootView: root)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.panelSize), styleMask: .borderless,
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.colorSpace = .sRGB
        window.appearance = NSAppearance(named: preset.theme == .dark ? .darkAqua : .aqua)
        window.contentView = host
        await session.prepare()
        settle()
    }

    func close() {
        XCTAssertFalse(window.isVisible)
        window.close()
        session.end()
    }

    /// Turns of the run loop until SwiftUI has applied the state of the store and the grid rests. They do
    /// not wait: macOS delays the timers of a background process, so `run(until:)` takes ten times longer.
    func settle() {
        var last: [CGRect] = [], still = 0
        for _ in 0..<40 where still < 4 {
            _ = RunLoop.main.run(mode: .default, before: Date())
            host.layoutSubtreeIfNeeded()
            let now = scrollView.map { [$0.frame, $0.contentView.bounds, $0.documentView?.frame ?? .zero] } ?? []
            still = now == last ? still + 1 : 0
            last = now
        }
    }

    var scrollView: NSScrollView? { Self.scrollView(in: host) }

    private static func scrollView(in view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }

    // MARK: Picture

    func bitmap() throws -> NSBitmapImageRep {
        let width = Int(host.bounds.width) * Self.scale, height = Int(host.bounds.height) * Self.scale
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32)?
            .retagging(with: .sRGB))
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep
    }

    func picture() throws -> ScenePicture { try ScenePicture(bitmap()) }

    // MARK: Accessibility

    func tiles() throws -> [SceneTileElement] {
        let elements = SceneTileElement.all(in: host).filter { $0.label.contains(", scene ") }
        return elements.sorted { ($0.number ?? 0) < ($1.number ?? 0) }
    }

    func tile(_ number: Int) throws -> SceneTileElement {
        try XCTUnwrap(tiles().first { $0.number == number }, "tile \(number)")
    }

    /// The frame of an element in points of the picture, from the top left corner.
    func frame(_ element: SceneTileElement) -> CGRect {
        let rect = window.convertFromScreen(element.screenFrame)
        return CGRect(x: rect.minX, y: host.bounds.height - rect.maxY, width: rect.width, height: rect.height)
    }

    /// The numbers of the tiles with a complete focus outline.
    func focusedNumbers(in picture: ScenePicture, of tiles: [SceneTileElement]? = nil) throws -> [Int] {
        try (tiles ?? self.tiles()).filter { picture.hasFocusOutline(in: frame($0)) }.compactMap(\.number)
    }
}

/// An element of the hosted accessibility tree, read as an assistive program reads it.
@MainActor
struct SceneTileElement {
    let object: NSObject

    static func all(in root: NSObject, depth: Int = 0) -> [SceneTileElement] {
        let children = SceneTileElement(object: root).value("accessibilityChildren") as? [NSObject] ?? []
        return [SceneTileElement(object: root)] + (depth > 30 ? [] : children.flatMap { all(in: $0, depth: depth + 1) })
    }

    func value(_ name: String) -> Any? {
        let selector = NSSelectorFromString(name)
        return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() : nil
    }

    private func flag(_ name: String) -> Bool {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector), let method = object.method(for: selector) else { return false }
        typealias Getter = @convention(c) (NSObject, Selector) -> Bool
        return unsafeBitCast(method, to: Getter.self)(object, selector)
    }

    var label: String { value("accessibilityLabel") as? String ?? "" }
    var help: String { value("accessibilityHelp") as? String ?? "" }
    var isSelected: Bool { flag("isAccessibilitySelected") }
    var isEnabled: Bool { flag("isAccessibilityEnabled") }
    @discardableResult func press() -> Bool { flag("accessibilityPerformPress") }

    var screenFrame: CGRect {
        let selector = NSSelectorFromString("accessibilityFrame")
        guard object.responds(to: selector), let method = object.method(for: selector) else { return .zero }
        typealias Getter = @convention(c) (NSObject, Selector) -> CGRect
        return unsafeBitCast(method, to: Getter.self)(object, selector)
    }

    var actions: [NSAccessibilityCustomAction] { value("accessibilityCustomActions") as? [NSAccessibilityCustomAction] ?? [] }

    @discardableResult func perform(_ name: String) throws -> Bool {
        let action = try XCTUnwrap(actions.first { $0.name == name }, "action \(name) of \(label)")
        if let handler = action.handler { return handler() }
        let target = try XCTUnwrap(action.target as? NSObject), selector = try XCTUnwrap(action.selector)
        _ = target.perform(selector, with: action)
        return true
    }

    /// The number in "Movie night, scene 1".
    var number: Int? {
        label.components(separatedBy: ", scene ").last.flatMap { Int($0.prefix { $0.isNumber }) }
    }
}

/// The pixels of a rendered panel, addressed in points.
struct ScenePicture: Equatable {
    struct Color: Equatable {
        var r: Int, g: Int, b: Int
        func isClose(to other: Color, _ tolerance: Int = 6) -> Bool {
            max(abs(r - other.r), abs(g - other.g), abs(b - other.b)) <= tolerance
        }
        private var luminance: Double {
            func linear(_ value: Int) -> Double {
                let c = Double(value) / 255
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        /// WCAG contrast: luminance only, so it is the same without color.
        func contrast(to other: Color) -> Double {
            (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05)
        }
    }

    let width: Int
    let height: Int
    let pixels: [UInt8]

    init(_ rep: NSBitmapImageRep) throws {
        width = rep.pixelsWide
        height = rep.pixelsHigh
        let data = try XCTUnwrap(rep.bitmapData)
        XCTAssertEqual(rep.bytesPerRow, width * 4)
        pixels = Array(UnsafeBufferPointer(start: data, count: width * height * 4))
    }

    func contains(_ point: CGPoint) -> Bool {
        let x = Int(point.x * CGFloat(SceneFocusFixture.scale)), y = Int(point.y * CGFloat(SceneFocusFixture.scale))
        return x >= 0 && y >= 0 && x < width && y < height
    }

    func color(_ point: CGPoint) -> Color {
        let x = Int(point.x * CGFloat(SceneFocusFixture.scale)), y = Int(point.y * CGFloat(SceneFocusFixture.scale))
        let i = (y * width + x) * 4
        return Color(r: Int(pixels[i]), g: Int(pixels[i + 1]), b: Int(pixels[i + 2]))
    }

    /// Points on the straight sides of a tile, `inset` from its edge.
    static func sides(of frame: CGRect, inset: CGFloat) -> [CGPoint] {
        let xs = stride(from: frame.minX + 14, through: frame.maxX - 14, by: 1)
        let ys = stride(from: frame.minY + 14, through: frame.maxY - 14, by: 1)
        return xs.flatMap { [CGPoint(x: $0, y: frame.minY + inset), CGPoint(x: $0, y: frame.maxY - inset)] }
            + ys.flatMap { [CGPoint(x: frame.minX + inset, y: $0), CGPoint(x: frame.maxX - inset, y: $0)] }
    }

    func colors(of frame: CGRect, inset: CGFloat) -> [Color]? {
        let points = Self.sides(of: frame, inset: inset)
        return points.allSatisfy(contains) ? points.map(color) : nil
    }

    /// One solid line 5–7 points inside all four sides, with 3:1 to the fill on both sides of it.
    func hasFocusOutline(in frame: CGRect) -> Bool {
        guard let line = colors(of: frame, inset: 6), let outside = colors(of: frame, inset: 4),
              let inside = colors(of: frame, inset: 8.5), let first = line.first else { return false }
        return line.allSatisfy { $0.isClose(to: first) }
            && zip(line, outside).allSatisfy { $0.contrast(to: $1) >= 3 }
            && zip(line, inside).allSatisfy { $0.contrast(to: $1) >= 3 }
    }

    /// Dashes on the edge: the line there is broken many times.
    func hasDropOutline(in frame: CGRect) -> Bool {
        guard let edge = colors(of: frame, inset: 1.5), let fill = colors(of: frame, inset: 4)?.first else { return false }
        let share = Double(edge.count { !$0.isClose(to: fill, 40) }) / Double(edge.count)
        return share > 0.4 && share < 0.8
    }
}
