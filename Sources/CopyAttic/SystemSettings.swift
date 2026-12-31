import AppKit

@MainActor
enum SystemSettings {
    static func openClipboard() { open("com.apple.settings.PrivacySecurity.extension?Privacy_Pasteboard") }
    static func openAccessibility() { open("com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility") }

    private static func open(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}

enum AppInfo {
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    static let developer = "Arjin Joshi"
    static let home = URL(string: "https://github.com/arjinjoshi/CopyAttic")!
    static let terms = URL(string: "https://github.com/arjinjoshi/CopyAttic/blob/main/TERMS.md")!
    static let privacy = URL(string: "https://github.com/arjinjoshi/CopyAttic/blob/main/PRIVACY.md")!
}
