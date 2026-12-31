import ServiceManagement

@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns a message for the user if macOS refused.
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            return "macOS didn\u{2019}t allow the change: \(error.localizedDescription)"
        }
        if on, SMAppService.mainApp.status == .requiresApproval {
            return "Turn CopyAttic on in System Settings \u{203A} General \u{203A} Login Items."
        }
        return nil
    }
}
