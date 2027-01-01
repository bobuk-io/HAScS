#if DEBUG
import AppKit
import SwiftUI
import BobukSystem
import BobukUI
import HAScSCore

// The offline focus demo (docs/testing-scene-focus.md): the production panel view and key commands on
// made-up scenes. Debug builds only. The texts of its own controls are the preset names of the command
// line and of the pictures, so they are not translated.

/// One case of the focus matrix, written `nine/hover-first/dark`.
struct SceneFocusPreset: Hashable, CustomStringConvertible {
    enum Count: String, CaseIterable {
        case five, nine
        var number: Int { self == .five ? 5 : 9 }
    }
    enum Theme: String, CaseIterable { case light, dark }
    /// `…-first` and `…-ordinary` name the selected tile; for `unavailable-…`, the unavailable one.
    enum State: String, CaseIterable {
        case idleFirst = "idle-first", idleOrdinary = "idle-ordinary", idleLast = "idle-last"
        case hoverFirst = "hover-first", hoverOrdinary = "hover-ordinary"
        case unavailableFirst = "unavailable-first", unavailableOrdinary = "unavailable-ordinary"
        case reorderFirst = "reorder-first", reorderOrdinary = "reorder-ordinary"
        case reorderUnavailableFirst = "reorder-unavailable-first"
        case reorderUnavailableOrdinary = "reorder-unavailable-ordinary"
        case dropFirst = "drop-first", dropOrdinary = "drop-ordinary", dropSelected = "drop-selected"
        case busyFirst = "busy-first", busyOrdinary = "busy-ordinary"
        case successFirst = "success-first", successOrdinary = "success-ordinary"
        case errorFirst = "error-first", errorOrdinary = "error-ordinary"
    }

    var count = Count.nine
    var state = State.idleFirst
    var theme = Theme.light

    static let all = Count.allCases.flatMap { count in
        State.allCases.flatMap { state in Theme.allCases.map { SceneFocusPreset(count: count, state: state, theme: $0) } }
    }

    var description: String { "\(count.rawValue)/\(state.rawValue)/\(theme.rawValue)" }
    var fileName: String { description.replacingOccurrences(of: "/", with: "_") }
}

extension SceneFocusPreset {
    static let ordinaryNumber = 4

    /// The numbers of the scenes that Home Assistant reports as unavailable.
    var unavailable: Set<Int> {
        switch state {
        case .unavailableFirst, .reorderUnavailableFirst: [1]
        case .unavailableOrdinary, .reorderUnavailableOrdinary: [Self.ordinaryNumber]
        default: []
        }
    }

    var selectedNumber: Int {
        switch state {
        case .idleFirst, .hoverFirst, .unavailableOrdinary, .reorderFirst, .reorderUnavailableFirst,
             .dropFirst, .busyFirst, .successFirst, .errorFirst: 1
        case .unavailableFirst: 2 // the first scene that can run
        case .idleLast: count.number
        case .idleOrdinary, .hoverOrdinary, .reorderOrdinary, .reorderUnavailableOrdinary, .dropOrdinary,
             .dropSelected, .busyOrdinary, .successOrdinary, .errorOrdinary: Self.ordinaryNumber
        }
    }

    var hoveredNumber: Int? {
        switch state {
        case .hoverFirst: Self.ordinaryNumber
        case .hoverOrdinary: 1
        default: nil
        }
    }

    var dropTargetNumber: Int? {
        switch state {
        case .dropFirst, .dropSelected: Self.ordinaryNumber
        case .dropOrdinary: 1
        default: nil
        }
    }

    var reorders: Bool {
        switch state {
        case .reorderFirst, .reorderOrdinary, .reorderUnavailableFirst, .reorderUnavailableOrdinary,
             .dropFirst, .dropOrdinary, .dropSelected: true
        default: false
        }
    }

    /// The answer of the mock server to an activation; the preset itself sends one if it is not nil.
    var activation: SceneFocusTransport.Answer? {
        switch state {
        case .busyFirst, .busyOrdinary: .never
        case .successFirst, .successOrdinary: .success
        case .errorFirst, .errorOrdinary: .serverError
        default: nil
        }
    }
}

/// `--scene-focus-demo[=nine/hover-first/dark] [--check]`
struct SceneFocusDemoRequest: Equatable {
    struct Invalid: Error, CustomStringConvertible {
        let argument: String
        var description: String {
            """
            unknown demo argument \(argument)
            Usage: HAScS \(SceneFocusDemoFlag.name)[=<count>/<state>/<theme>] [--check]
              count: \(SceneFocusPreset.Count.allCases.map(\.rawValue).joined(separator: ", "))
              state: \(SceneFocusPreset.State.allCases.map(\.rawValue).joined(separator: ", "))
              theme: \(SceneFocusPreset.Theme.allCases.map(\.rawValue).joined(separator: ", "))
            """
        }
    }

    var preset = SceneFocusPreset()
    /// Run every preset without showing a window, then quit.
    var checks = false

    init(arguments: [String]) throws {
        for argument in arguments {
            if argument == "--check" { checks = true; continue }
            if argument == SceneFocusDemoFlag.name { continue }
            guard argument.hasPrefix(SceneFocusDemoFlag.name + "="),
                  let preset = SceneFocusPreset.all.first(where: {
                      $0.description == argument.dropFirst(SceneFocusDemoFlag.name.count + 1)
                  }) else { throw Invalid(argument: argument) }
            self.preset = preset
        }
    }
}

/// The mock Home Assistant: answers in memory and never opens a connection.
@MainActor @Observable
final class SceneFocusTransport: HTTPTransport {
    enum Answer { case success, serverError, never }

    @ObservationIgnored private let scenes: Data
    @ObservationIgnored var answer: Answer
    /// The HTTP status of the scene list; another one than 200 is a home that cannot be reached.
    @ObservationIgnored var listStatus = 200
    private(set) var requests: [URLRequest] = []
    var posts: [URLRequest] { requests.filter { $0.httpMethod != "GET" } }

    init(scenes: Data, answer: Answer) {
        self.scenes = scenes
        self.answer = answer
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        let isActivation = request.httpMethod != "GET"
        if isActivation && answer == .never { try await Task.sleep(for: .seconds(86_400)) }
        let status = isActivation ? (answer == .serverError ? 500 : 200) : listStatus
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            throw URLError(.badURL)
        }
        return (isActivation ? Data("[]".utf8) : scenes, response)
    }
}

private final class MemoryCredentials: CredentialStorage {
    private var value: Configuration?
    init(_ value: Configuration) { self.value = value }
    func read() throws -> Configuration? { value }
    func save(_ configuration: Configuration) throws { value = configuration }
}

/// Preferences in memory. A temporary suite would leave an empty file in ~/Library/Preferences for each
/// session, and would still see the preferences of other apps, also of the earlier HAScS.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func dictionary(forKey key: String) -> [String: Any]? { values[key] as? [String: Any] }
    override func persistentDomain(forName name: String) -> [String: Any]? { nil }
    var all: [String: Any] { values }
}

/// One preset with its own store: preferences and credentials in memory and the mock server.
@MainActor
final class SceneFocusSession {
    private static let samples: [(id: String, name: String, icon: String)] = [
        ("scene.movie_night", "Movie night", "mdi:movie"), ("scene.good_morning", "Good morning", "mdi:clock"),
        ("scene.dinner", "Dinner", "mdi:candelabra"), ("scene.reading", "Reading", "mdi:lightbulb-night-outline"),
        ("scene.sleep", "Sleep", "mdi:sleep"), ("scene.away", "Away", "mdi:camera-account"),
        ("scene.bright", "Bright light", "mdi:ceiling-light"), ("scene.party", "Party", "mdi:party-popper"),
        ("scene.evening", "Evening", "mdi:weather-night"),
    ]

    let preset: SceneFocusPreset
    let store: SceneStore
    let transport: SceneFocusTransport
    let defaults: MemoryDefaults
    private var activation: Task<Bool, Never>?

    init(_ preset: SceneFocusPreset, unavailable: Set<Int>? = nil) throws {
        self.preset = preset
        let unavailable = unavailable ?? preset.unavailable
        guard let defaults = MemoryDefaults(suiteName: nil) else { throw ConfigurationError.notFound }
        self.defaults = defaults
        let samples = Self.samples.prefix(preset.count.number)
        // The saved order is there, so the store has nothing to take from an earlier version of the app.
        defaults.set(Dictionary(uniqueKeysWithValues: samples.enumerated().map { ($1.id, $0 + 1) }), forKey: "sceneAssignments.v1")
        let scenes: [[String: Any]] = samples.enumerated().map { index, sample in
            ["entity_id": sample.id, "state": unavailable.contains(index + 1) ? "unavailable" : "unknown",
             "attributes": ["friendly_name": sample.name, "icon": sample.icon]]
        }
        transport = SceneFocusTransport(scenes: try JSONSerialization.data(withJSONObject: scenes),
                                        answer: preset.activation ?? .success)
        guard let url = URL(string: "https://demo.invalid") else { throw ConfigurationError.invalidURL }
        let credentials = MemoryCredentials(try Configuration(baseURL: url, token: "demo"))
        store = SceneStore(defaults: defaults,
                           configuration: ConfigurationRepository(storage: credentials, defaults: defaults,
                                                                  legacyLoader: { throw ConfigurationError.notFound }),
                           transport: transport)
    }

    var pointer: ScenePointerPreview? {
        guard preset.hoveredNumber != nil || preset.dropTargetNumber != nil else { return nil }
        // From the saved order: the view exists before the scenes are loaded.
        func id(_ number: Int?) -> String? { number.map { Self.samples[$0 - 1].id } }
        return ScenePointerPreview(hoveredID: id(preset.hoveredNumber), dropTargetID: id(preset.dropTargetNumber))
    }

    /// Bring the store to the preset with the commands that the keys use.
    func prepare() async {
        await store.refresh()
        if preset.reorders {
            store.beginReordering()
            store.selectForReordering(preset.selectedNumber)
        } else {
            while store.selectedNumber != preset.selectedNumber {
                let before = store.selectedNumber
                let lastRow = preset.state == .idleLast ? preset.count.number - 2 : 3
                store.moveSelection((before ?? 0) < lastRow ? .down : .right)
                if store.selectedNumber == before { return }
            }
        }
        guard preset.activation != nil, let number = store.selectedNumber else { return }
        let activation = Task { [store] in await store.activate(number: number) }
        self.activation = activation
        if preset.activation == .never {
            while transport.posts.isEmpty { await Task.yield() }
        } else {
            _ = await activation.value
        }
    }

    /// Stops the waiting request.
    func end() { activation?.cancel() }

    func view(activate: ((Int) -> Void)? = nil, close: @escaping () -> Void = {}, refresh: (() -> Void)? = nil,
              settings: @escaping () -> Void = {}) -> some View {
        ScenePanelView(store: store,
                       activate: activate ?? { [store] number in Task { await store.activate(number: number) } },
                       close: close, refresh: refresh ?? { [store] in Task { await store.refresh() } }, settings: settings)
            .environment(\.scenePointerPreview, pointer)
    }
}

@MainActor @Observable
final class SceneFocusDemoModel {
    var preset: SceneFocusPreset { didSet { reload() } }
    private(set) var session: SceneFocusSession?
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(preset: SceneFocusPreset) { self.preset = preset }

    /// The preset from its start, as if the panel was closed and opened again.
    func reload() {
        end()
        guard let next = try? SceneFocusSession(preset) else { return }
        loading = Task {
            await next.prepare()
            if Task.isCancelled { next.end() } else { session = next }
        }
    }

    func end() {
        loading?.cancel()
        session?.end()
        session = nil
    }

    func activate(_ number: Int) {
        guard let session else { return }
        Task {
            guard await session.store.activate(number: number) else { return }
            // The app hides its panel after this time.
            try? await Task.sleep(for: .milliseconds(850))
            session.store.resetTransientState()
        }
    }

    var keys: ScenePanelKeys? {
        session.map { ScenePanelKeys(store: $0.store, activate: { [weak self] in self?.activate($0) },
                                     close: { [weak self] in self?.reload() }, openSettings: {}) }
    }
}

struct SceneFocusDemoView: View {
    static let size = NSSize(width: 662, height: 589)
    @Bindable var model: SceneFocusDemoModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("count", selection: $model.preset.count) {
                    ForEach(SceneFocusPreset.Count.allCases, id: \.self) { Text(verbatim: $0.rawValue) }
                }
                .pickerStyle(.segmented)
                Picker("state", selection: $model.preset.state) {
                    ForEach(SceneFocusPreset.State.allCases, id: \.self) { Text(verbatim: $0.rawValue) }
                }
                Picker("theme", selection: $model.preset.theme) {
                    ForEach(SceneFocusPreset.Theme.allCases, id: \.self) { Text(verbatim: $0.rawValue) }
                }
                .pickerStyle(.segmented)
                Text(verbatim: "POST \(model.session?.transport.posts.count ?? 0)").monospacedDigit()
            }
            .labelsHidden()
            .font(.caption)
            .frame(height: 44)
            if let session = model.session {
                session.view(activate: model.activate, close: model.reload).id(ObjectIdentifier(session))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

/// Starts only the demo window: no status item, Settings, deep link, stored credentials or real network.
@MainActor
final class SceneFocusDemoDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let request: SceneFocusDemoRequest
    let model: SceneFocusDemoModel
    private var window: ChromeWindow?
    private var keyMonitor: Any?

    init(request: SceneFocusDemoRequest) {
        self.request = request
        model = SceneFocusDemoModel(preset: request.preset)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(request.checks ? .prohibited : .accessory)
        let window = makeWindow()
        if request.checks {
            Task { await check() }
            return
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.window?.isKeyWindow == true, let keys = self.model.keys else { return event }
            return keys.handle(event) ? nil : event
        }
        model.reload()
        window.center()
        AppActivation.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func makeWindow() -> ChromeWindow {
        let size = ChromeMetrics.windowSize(forBody: SceneFocusDemoView.size)
        let window = ChromeWindow(contentRect: NSRect(origin: .zero, size: size),
                                  style: RemoteStyle.palette.chromeStyle, resizable: false, showsTitle: true)
        window.title = "HAScS \(SceneFocusDemoFlag.name)"
        window.setContent(SceneFocusDemoView(model: model))
        window.delegate = self
        self.window = window
        followTheme()
        return window
    }

    private func followTheme() {
        withObservationTracking {
            window?.appearance = NSAppearance(named: model.preset.theme == .dark ? .darkAqua : .aqua)
        } onChange: { [weak self] in
            Task { @MainActor in self?.followTheme() }
        }
    }

    /// The whole startup and every preset, without a visible window. The script runs it with traps for
    /// the Keychain, global hotkeys and the network.
    private func check() async {
        var failures: [String] = []
        for preset in SceneFocusPreset.all {
            guard let session = try? SceneFocusSession(preset) else { failures.append("\(preset)"); continue }
            await session.prepare()
            let expected = preset.activation == nil ? 0 : 1
            if session.store.selectedNumber != preset.selectedNumber || session.transport.posts.count != expected
                || session.transport.requests.contains(where: { $0.url?.host() != "demo.invalid" }) {
                failures.append("\(preset)")
            }
            session.end()
        }
        print("DEMO_CHECK presets=\(SceneFocusPreset.all.count) failed=\(failures.count) \(failures.joined(separator: " "))")
        fflush(stdout)
        exit(failures.isEmpty ? 0 : 1)
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        model.end()
    }
}
#endif
