import BobukCore
import Foundation

/// The words of HAScS: English in the code, uk and ru in `Resources`. BobukKit chooses the language, also
/// the one of `InterfaceLanguage`; `Scripts/release/localize.py` finds every `L("…")` in the code.
public enum L10n {
    static let bundle = "HAScS_HAScSCore.bundle"
    public static let speech = Speech(bundle: bundle)
}

public func L(_ phrase: Phrase) -> String { L10n.speech.say(phrase) }
/// A number with its word: `L(3, "%@ scene|%@ scenes")`.
public func L(_ count: Int, _ phrase: Phrase) -> String { L10n.speech.say(count, phrase) }

public enum InterfaceLanguage: String, CaseIterable, Identifiable {
    case system, en, uk, ru
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .system: L("System language")
        case .en: "English"
        case .uk: "Українська"
        case .ru: "Русский"
        }
    }
    public static func selected(in defaults: UserDefaults = .standard) -> Self {
        Self(rawValue: defaults.string(forKey: "interfaceLanguage") ?? "system") ?? .system
    }
    public func save(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: "interfaceLanguage")
        if self == .system {
            defaults.removeObject(forKey: "AppleLanguages")
        } else {
            defaults.set([rawValue], forKey: "AppleLanguages")
        }
    }
}
