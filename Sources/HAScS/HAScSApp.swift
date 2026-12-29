import AppKit

@main
@MainActor
struct HAScSApp {
    static func main() {
        let delegate: any NSApplicationDelegate
        do {
            delegate = try makeDelegate(arguments: Array(CommandLine.arguments.dropFirst())) { AppDelegate() }
        } catch {
            FileHandle.standardError.write(Data("HAScS: \(error)\n".utf8))
            exit(2)
        }
        let app = NSApplication.shared
        app.delegate = delegate
        // Keep the delegate alive for the entire AppKit run loop.
        withExtendedLifetime(delegate) { app.run() }
    }

    /// The focus demo is chosen before `normal` runs: the normal delegate creates the store of the real
    /// Keychain, preferences and network. A wrong demo argument is an error, never a normal start.
    static func makeDelegate(arguments: [String],
                             normal: () -> any NSApplicationDelegate) throws -> any NSApplicationDelegate {
        guard arguments.contains(where: { $0.hasPrefix(SceneFocusDemoFlag.name) }) else { return normal() }
        #if DEBUG
        return SceneFocusDemoDelegate(request: try SceneFocusDemoRequest(arguments: arguments))
        #else
        throw SceneFocusDemoFlag.OnlyInDebugBuilds()
        #endif
    }
}

enum SceneFocusDemoFlag {
    static let name = "--scene-focus-demo"
    struct OnlyInDebugBuilds: Error, CustomStringConvertible {
        var description: String { "\(SceneFocusDemoFlag.name) works only in a debug build" }
    }
}
