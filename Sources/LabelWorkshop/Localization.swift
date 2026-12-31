import AppKit

/// User interface language.
///
/// Norwegian strings are the keys in the source; `Resources/en.lproj/Localizable.strings` maps them to
/// English. SwiftUI localizes string literals on its own through `Bundle.main`; everything that reaches
/// the interface as a plain `String` goes through `tr` / `trf`.
enum AppLanguage {
    static let norwegian = "nb"
    static let english = "en"
    /// UserDefaults key holding "system", "nb" or "en".
    static let preferenceKey = "appLanguage"
    static let systemChoice = "system"
    /// Debug aid: forces the language for one run (LABELWORKSHOP_LANG=en|nb).
    static let environmentKey = "LABELWORKSHOP_LANG"

    private static func normalized(_ identifier: String?) -> String? {
        guard let code = identifier?.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first else { return nil }
        switch code {
        case "nb", "no", "nn": return norwegian
        case "en": return english
        default: return nil
        }
    }

    /// Language of the system: Norwegian for nb/no/nn, English for everything else.
    static var systemLanguage: String {
        normalized(systemLanguages.first) == norwegian ? norwegian : english
    }

    /// The user's language list, ignoring any override this process has installed.
    private static let systemLanguages: [String] = {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String]
        return global ?? Locale.preferredLanguages
    }()

    /// The language the user asked for: environment override, then the menu choice, then the system.
    private static let requested: String = {
        if let forced = normalized(ProcessInfo.processInfo.environment[environmentKey]) { return forced }
        if let chosen = normalized(UserDefaults.standard.string(forKey: preferenceKey)) { return chosen }
        return systemLanguage
    }()

    /// Makes `Bundle.main` (and with it SwiftUI and AppKit) pick the requested language for this process.
    /// Must run before anything asks the bundle for a localized string. Nothing is written to disk.
    static func activate() {
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["AppleLanguages"] = [requested]
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }

    /// The language actually in effect ("nb" or "en"). Falls back to Norwegian, the language of the
    /// source strings, when the binary runs outside the app bundle and has no string tables.
    static let current: String = {
        activate()
        guard Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: english) != nil else {
            return norwegian
        }
        return normalized(Bundle.main.preferredLocalizations.first) ?? norwegian
    }()

    static var isEnglish: Bool { current == english }

    /// String table for the language in effect.
    fileprivate static let bundle: Bundle = {
        guard let path = Bundle.main.path(forResource: current, ofType: "lproj"), let bundle = Bundle(path: path) else { return .main }
        return bundle
    }()

    /// English string table as a dictionary (nil when the app bundle has none); used by the self-test.
    static func englishTable() -> [String: String]? {
        guard let url = Bundle.main.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: english),
              let data = try? Data(contentsOf: url),
              let table = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: String] else { return nil }
        return table
    }

    // MARK: User choice

    static var preference: String {
        let stored = UserDefaults.standard.string(forKey: preferenceKey) ?? systemChoice
        return [systemChoice, norwegian, english].contains(stored) ? stored : systemChoice
    }

    /// Stores the menu choice. The new language is used from the next launch.
    static func setPreference(_ choice: String) {
        guard choice != preference else { return }
        if choice == systemChoice {
            UserDefaults.standard.removeObject(forKey: preferenceKey)
        } else {
            UserDefaults.standard.set(choice, forKey: preferenceKey)
        }
        let effective = choice == systemChoice ? systemLanguage : choice
        guard effective != current else { return }
        let alert = NSAlert()
        // Shown in both languages: the reader may not understand the one currently in use.
        alert.messageText = "Språk / Language"
        alert.informativeText = "Endringen gjelder når appen er startet på nytt.\nThe change takes effect after restarting the app."
        alert.addButton(withTitle: "Start på nytt / Restart")
        alert.addButton(withTitle: "Senere / Later")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        relaunch()
    }

    private static func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", Bundle.main.bundleURL.path]
        guard Bundle.main.bundleURL.pathExtension == "app", (try? process.run()) != nil else { return }
        NSApp.terminate(nil)
    }
}

/// Localized version of a Norwegian source string.
func tr(_ key: String) -> String {
    AppLanguage.bundle.localizedString(forKey: key, value: key, table: nil)
}

/// Localized format string (`%@`, `%lld`, `%.0f` …) filled in with the arguments.
func trf(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: tr(key), arguments: arguments)
}
