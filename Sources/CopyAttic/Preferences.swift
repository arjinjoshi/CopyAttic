import CopyAtticCore
import Foundation
import Observation

struct ExcludedApp: Codable, Identifiable, Hashable {
    var id: String
    var name: String
}

@MainActor @Observable
final class Preferences {
    @ObservationIgnored private let defaults: UserDefaults

    var retention: Retention { didSet { defaults.set(retention.rawValue, forKey: "retentionDays") } }
    var shortcut: Shortcut { didSet { save(shortcut, "shortcut") } }
    var pastesOnClick: Bool { didSet { defaults.set(pastesOnClick, forKey: "pastesOnClick") } }
    var alwaysPlainText: Bool { didSet { defaults.set(alwaysPlainText, forKey: "alwaysPlainText") } }
    var savesImages: Bool { didSet { defaults.set(savesImages, forKey: "savesImages") } }
    var savesScreenshots: Bool { didSet { defaults.set(savesScreenshots, forKey: "savesScreenshots") } }
    var screenshotRetention: Retention { didSet { defaults.set(screenshotRetention.rawValue, forKey: "screenshotRetentionDays") } }
    /// The user's permission to read the folder where screenshots are saved.
    var screenshotFolder: Data? { didSet { defaults.set(screenshotFolder, forKey: "screenshotFolder") } }
    var excludedApps: [ExcludedApp] { didSet { save(excludedApps, "excludedApps") } }
    var hasSeenWelcome: Bool { didSet { defaults.set(hasSeenWelcome, forKey: "hasSeenWelcome") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        retention = defaults.object(forKey: "retentionDays").flatMap { $0 as? Int }.map(Retention.init) ?? .standard
        shortcut = Self.load("shortcut", defaults) ?? .standard
        pastesOnClick = defaults.bool(forKey: "pastesOnClick")
        alwaysPlainText = defaults.bool(forKey: "alwaysPlainText")
        let savesImages = defaults.object(forKey: "savesImages") as? Bool ?? true
        self.savesImages = savesImages
        // Whoever had switched off saving images before there was a setting for screenshots doesn't want those either.
        if defaults.object(forKey: "savesScreenshots") == nil { defaults.set(savesImages, forKey: "savesScreenshots") }
        savesScreenshots = defaults.bool(forKey: "savesScreenshots")
        screenshotRetention = (defaults.object(forKey: "screenshotRetentionDays") as? Int).map(Retention.init) ?? .screenshotStandard
        screenshotFolder = defaults.data(forKey: "screenshotFolder")
        excludedApps = Self.load("excludedApps", defaults) ?? Self.passwordApps
        hasSeenWelcome = defaults.bool(forKey: "hasSeenWelcome")
    }

    static let passwordApps = [
        ExcludedApp(id: "com.apple.Passwords", name: "Passwords"),
        ExcludedApp(id: "com.apple.keychainaccess", name: "Keychain Access"),
        ExcludedApp(id: "com.1password.1password", name: "1Password"),
        ExcludedApp(id: "com.bitwarden.desktop", name: "Bitwarden"),
        ExcludedApp(id: "com.dashlane.dashlanephonefinal", name: "Dashlane"),
        ExcludedApp(id: "com.lastpass.LastPass", name: "LastPass"),
        ExcludedApp(id: "org.keepassxc.keepassxc", name: "KeePassXC"),
        ExcludedApp(id: "me.proton.pass.electron", name: "Proton Pass"),
    ]

    private func save(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<Value: Decodable>(_ key: String, _ defaults: UserDefaults) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }
}
