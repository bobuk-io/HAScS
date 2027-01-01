import SwiftUI
import HAScSCore
import BobukUI

enum RemoteStyle {
    static let featured = Color(red: 0.25, green: 0.30, blue: 0.25)
    static let featuredText = Color(red: 0.96, green: 0.96, blue: 0.92)
    static let accent = Color(red: 0.70, green: 0.36, blue: 0.22)
    /// System colors with the HAScS accent: the panel's hints and buttons and the Settings window chrome.
    /// `badgeInk` is the label on the accent, in both themes: white has 4.6:1 there, the label color less.
    static var palette: PickerPalette {
        PickerPalette(surface: NSColor.windowBackgroundColor, text: NSColor.labelColor,
                      secondary: NSColor.secondaryLabelColor, accent: NSColor(accent),
                      border: NSColor.separatorColor, badgeInk: NSColor.white)
    }
    /// The simple buttons of the panel; the scene tiles draw themselves.
    static func button(prominent: Bool = false) -> QuietButtonStyle {
        QuietButtonStyle(palette: palette, prominent: prominent, height: buttonHeight)
    }
    static let buttonHeight: CGFloat = 24
}

/// A fixed hover or drop target for the focus demo and its pictures: a pointer cannot stand on a tile
/// there. The app never sets it.
struct ScenePointerPreview: Equatable {
    var hoveredID: String?
    var dropTargetID: String?
}

private struct ScenePointerPreviewKey: EnvironmentKey {
    static let defaultValue: ScenePointerPreview? = nil
}

extension EnvironmentValues {
    var scenePointerPreview: ScenePointerPreview? {
        get { self[ScenePointerPreviewKey.self] }
        set { self[ScenePointerPreviewKey.self] = newValue }
    }
}

struct ScenePanelView: View {
    let store: SceneStore
    let activate: (Int) -> Void
    let close: () -> Void
    let refresh: () -> Void
    let settings: () -> Void
    @State private var dropTargetID: String?
    @Environment(\.scenePointerPreview) private var pointerPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            title
            content
            footer
        }
        .frame(width: 622, height: 505)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.primary.opacity(0.10)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(L("Home Assistant scene remote")))
        .onChange(of: store.isReordering) { dropTargetID = nil }
    }

    private var header: some View {
        HStack {
            Image(systemName: "house")
                .foregroundStyle(RemoteStyle.accent)
                .accessibilityHidden(true)
            Text("HAScS").font(.system(.caption, design: .rounded, weight: .semibold))
            Spacer()
            Circle().fill(statusColor).frame(width: 6, height: 6).accessibilityHidden(true)
            Text(statusLabel).font(.caption2).foregroundStyle(.secondary)
            if !store.isReordering && store.status == .ready && store.slots.count > 1 {
                Button(action: store.beginReordering) {
                    Label { Text(L("Reorder")) } icon: { Image(systemName: "arrow.up.arrow.down") }
                }
                .buttonStyle(RemoteStyle.button())
                .disabled(store.isActivating || store.successName != nil)
                .help(Text(L("Reorder scenes")))
                .accessibilityLabel(Text(L("Reorder scenes")))
            }
            GlyphButton(.settings, label: L("Home Assistant settings"), palette: RemoteStyle.palette,
                        width: 22, height: 22, glyphSize: 15, action: settings)
                .padding(.leading, 4)
                .padding(.trailing, -4) // the glyph, not its hit area, ends at the edge of the tiles
        }
        // The same with and without the Reorder button, so the tiles do not jump.
        .frame(height: RemoteStyle.buttonHeight)
        .padding(.horizontal, 25)
        .padding(.top, 25)
    }

    private var title: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Home scenes")).font(.system(size: 28, weight: .semibold)).tracking(-0.8)
                Text(store.isReordering ? L("Drag tiles to reorder. Scenes will not run.") : L("Choose a scene or press a number"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if store.status == .ready {
                Text(L(store.totalScenes, "%@ scene|%@ scenes"))
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.10)))
            }
        }
        .padding(.horizontal, 25)
        .padding(.top, 25)
        .padding(.bottom, 18)
    }

    @ViewBuilder private var content: some View {
        switch store.status {
        case .loading:
            VStack(spacing: 12) {
                ProgressView().controlSize(.regular)
                Text(L("Loading scenes…")).font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .error(let message):
            emptyState(symbol: "wifi.slash", title: L("Cannot connect to your home"), message: Text(message))
        case .ready:
            if store.slots.isEmpty {
                emptyState(symbol: "square.grid.2x2", title: L("Your scenes will appear here"),
                           message: Text(L("Create a scene in Home Assistant, then refresh the list.")))
            } else {
                sceneGrid
            }
        }
    }

    private var sceneGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            // First tile spans two columns, like the chosen design. With more than
            // five scenes, the same compact grid scrolls without hiding any slot.
            ScrollViewReader { proxy in
                ScrollView {
                    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                        let rows = SceneGridLayout.rows(for: store.slots)
                        ForEach(rows) { row in
                            GridRow {
                                ForEach(row.slots) { slot in
                                    sceneTile(slot, featured: row.featured && slot.id == store.slots.first?.id)
                                    .id(slot.id)
                                    .gridCellColumns(row.featured && slot.id == store.slots.first?.id ? 2 : 1)
                                }
                                if row.featured && row.slots.count == 1 { Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                            }
                        }
                    }
                }
                .scrollIndicators(.automatic)
                // Also at first: the only available scene can stand below the visible rows.
                .onChange(of: store.selectedNumber, initial: true) {
                    if let id = store.slots.first(where: { $0.number == store.selectedNumber })?.id {
                        proxy.scrollTo(id, anchor: nil)
                    }
                }
            }
            if let message = store.activationError {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption2).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(message)
            } else if store.totalScenes > 9 {
                Text(L("Showing 9 of \(store.totalScenes) scenes. Only keys 1–9 are available."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 25)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if let success = store.successName {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 34)).foregroundStyle(.green)
                    Text(success).font(.title3.weight(.semibold))
                    Text(L("Activation request sent")).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.regularMaterial)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder
    private func sceneTile(_ slot: SceneSlot, featured: Bool) -> some View {
        let tile = SceneTile(slot: slot, featured: featured,
                             selected: slot.number == store.selectedNumber,
                             busy: store.isActivating, editing: store.isReordering) {
            if store.isReordering { store.selectForReordering(slot.number) }
            else { activate(slot.number) }
        }
        if store.isReordering {
            tile
                .draggable(slot.id)
                .dropDestination(for: String.self) { ids, _ in
                    dropTargetID = nil
                    return store.dropScenes(ids, on: slot.id)
                } isTargeted: { targeted in
                    if targeted { dropTargetID = slot.id }
                    else if dropTargetID == slot.id { dropTargetID = nil }
                }
                .overlay {
                    // Dashes on the edge: another shape than the solid, inset focus outline.
                    if (pointerPreview?.dropTargetID ?? dropTargetID) == slot.id {
                        RoundedRectangle(cornerRadius: SceneTile.cornerRadius)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [9, 6]))
                            .allowsHitTesting(false)
                    }
                }
                .contextMenu {
                    Button {
                        if let index = store.slots.firstIndex(where: { $0.id == slot.id }) {
                            store.moveScene(slot.id, toPosition: index - 1)
                        }
                    } label: { Text(L("Move earlier")) }
                    .disabled(slot.id == store.slots.first?.id)
                    Button {
                        if let index = store.slots.firstIndex(where: { $0.id == slot.id }) {
                            store.moveScene(slot.id, toPosition: index + 1)
                        }
                    } label: { Text(L("Move later")) }
                    .disabled(slot.id == store.slots.last?.id)
                }
                .accessibilityAction(named: Text(L("Move earlier"))) {
                    if let index = store.slots.firstIndex(where: { $0.id == slot.id }) {
                        store.moveScene(slot.id, toPosition: index - 1)
                    }
                }
                .accessibilityAction(named: Text(L("Move later"))) {
                    if let index = store.slots.firstIndex(where: { $0.id == slot.id }) {
                        store.moveScene(slot.id, toPosition: index + 1)
                    }
                }
        } else {
            tile
        }
    }

    private func emptyState(symbol: String, title: String, message: Text) -> some View {
        VStack(spacing: 11) {
            Image(systemName: symbol).font(.system(size: 27)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.headline)
            message.font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 360)
            HStack {
                Button(action: refresh) { Text(L("Refresh")) }
                Button(action: settings) { Text(L("Settings…")) }
            }
            .buttonStyle(RemoteStyle.button())
            .padding(.top, 5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 8) {
                if !store.isReordering, let last = store.lastSentName {
                    Text(L("Last request · \(last)")).lineLimit(1)
                    Spacer()
                }
                // Next to the last request the hints keep their width, and a long scene name is cut.
                ShortcutFooter(hints, palette: RemoteStyle.palette)
                    .fixedSize(horizontal: !store.isReordering && store.lastSentName != nil, vertical: false)
                if store.isReordering {
                    Button { store.finishReordering(save: false) } label: {
                        Text(L("Cancel"))
                    }
                    Button { store.finishReordering(save: true) } label: {
                        Text(L("Done"))
                    }
                    .buttonStyle(RemoteStyle.button(prominent: true))
                } else {
                    Button(action: close) { Text(L("esc  close")) }
                        .accessibilityLabel(Text(L("Close remote")))
                }
            }
            .buttonStyle(RemoteStyle.button())
            .font(.caption2).foregroundStyle(.secondary)
            .padding(.horizontal, 25)
            .frame(height: 44)
        }
    }

    /// The keys of the current mode. `ScenePanelKeys` handles them; the hints only name them.
    private var hints: [ShortcutHint] {
        if store.isReordering {
            return [.init(L("Shift + arrows"), L("move"), accessibilityDescription: L("Shift + arrows move"))]
        }
        let numbers = ShortcutHint("1–9", L("run"), accessibilityDescription: L("1–9 run"))
        return (store.lastSentName == nil ? [numbers] : []) + [.init("↑↓", L("select")), .init("↵", L("run"))]
    }

    private var statusLabel: String {
        switch store.status {
        case .loading: L("Connecting…")
        case .ready: "Home Assistant"
        case .error: L("Not connected")
        }
    }
    private var statusColor: Color {
        switch store.status {
        case .loading: .secondary
        case .ready: .green
        case .error: .orange
        }
    }
}

/// The keyboard selection of a tile: the focus outline of BobukKit's `PickerRow`, inside the tile and
/// apart from its edge. It takes no space in the grid, no clicks and no accessibility element.
struct SceneFocusIndicator: View {
    /// The outline and the tile have the same corner center.
    static let inset = SceneTile.cornerRadius - PickerMetrics.rowRadius
    let focused: Bool
    /// The ink of the outline; it must stand out from the fill of the tile.
    let ink: NSColor

    var body: some View {
        var palette = RemoteStyle.palette
        palette.text = ink
        return PickerRow(selected: false, focused: focused, palette: palette) { Color.clear }
            .padding(Self.inset)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct SceneTile: View {
    static let cornerRadius: CGFloat = 11
    let slot: SceneSlot
    let featured: Bool
    let selected: Bool
    let busy: Bool
    let editing: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePointerPreview) private var pointerPreview
    @State private var pointerInside = false

    private var hovering: Bool { pointerPreview.map { $0.hoveredID == slot.id } ?? pointerInside }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Image(systemName: symbol).font(.system(size: 22, weight: .regular)).accessibilityHidden(true)
                    Spacer()
                    if editing {
                        Image(systemName: "line.3.horizontal").font(.caption).accessibilityHidden(true)
                    }
                    Text("\(slot.number)").font(.caption2.monospacedDigit())
                        .frame(width: 23, height: 25)
                        .background(keyBackground, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(featured ? 0 : 0.12)))
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 16)
                Text(slot.scene.name).font(featured ? .title3 : .body).lineLimit(1).truncationMode(.tail)
                if !slot.scene.isAvailable { Text(L("Unavailable")).font(.caption2).padding(.top, 3) }
            }
            .foregroundStyle(featured ? RemoteStyle.featuredText : Color.primary)
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 120, maxHeight: 120, alignment: .leading)
            .background(tileBackground, in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
            .opacity(slot.scene.isAvailable ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled((!editing && !slot.scene.isAvailable) || busy)
        .onHover { pointerInside = $0 }
        .accessibilityLabel(accessibilityTitle)
        .accessibilityHint(Text(editing ? L("Select to move with Shift and arrow keys") : L("Run scene")))
        .accessibilityAddTraits(selected ? .isSelected : [])
        // Outside the button: a busy or unavailable tile fades, its focus does not.
        .overlay { SceneFocusIndicator(focused: selected, ink: focusInk) }
    }

    /// The dark featured fill needs its own light ink in both themes. A busy or unavailable tile fades
    /// towards the panel, where only the ink of the theme keeps its contrast.
    private var focusInk: NSColor {
        featured && slot.scene.isAvailable && !busy ? NSColor(RemoteStyle.featuredText) : .labelColor
    }

    private var accessibilityTitle: Text {
        if slot.scene.isAvailable {
            Text(L("\(slot.scene.name), scene \(slot.number)"))
        } else {
            Text(L("\(slot.scene.name), scene \(slot.number), unavailable"))
        }
    }

    private var tileBackground: Color {
        if featured { return hovering ? RemoteStyle.featured.opacity(0.87) : RemoteStyle.featured }
        return Color.primary.opacity(hovering ? 0.09 : (colorScheme == .dark ? 0.07 : 0.035))
    }
    private var keyBackground: Color {
        if featured { return Color.white.opacity(0.15) }
        return Color(nsColor: .controlBackgroundColor)
    }
    private var symbol: String {
        switch slot.scene.attributes.icon {
        case "mdi:camera-account": "camera"
        case "mdi:sleep": "moon.zzz"
        case "mdi:candelabra": "flame"
        case "mdi:clock": "clock"
        case "mdi:lightbulb-night-outline": "lightbulb"
        case let icon? where icon.contains("light"): "lightbulb"
        case let icon? where icon.contains("movie"): "film"
        case let icon? where icon.contains("sleep") || icon.contains("night"): "moon.stars"
        default: "sparkles"
        }
    }
}
