import AppKit

/// Orbi's language (Settings → Language). Applied through the app's own `AppleLanguages`, so
/// macOS picks the strings at launch; a change needs a relaunch.
enum AppLanguage: String, CaseIterable, Sendable {
    case english, turkish, system

    /// Writes the choice where Bundle looks for it on the next launch.
    func apply(to defaults: UserDefaults = .standard) {
        switch self {
        case .english: defaults.set(["en"], forKey: "AppleLanguages")
        case .turkish: defaults.set(["tr"], forKey: "AppleLanguages")
        case .system: defaults.removeObject(forKey: "AppleLanguages")
        }
    }

    /// The language the running app shows ("en" or "tr").
    static var current: String { Bundle.main.preferredLocalizations.first ?? "en" }
    static var isTurkish: Bool { current.hasPrefix("tr") }

    /// The setting this run started with, to tell whether a restart is pending.
    @MainActor static var atLaunch: AppLanguage?
}

@MainActor
enum AppRelauncher {
    /// Opens a fresh copy, then quits this one (a moment of overlap, never two for long).
    static func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
