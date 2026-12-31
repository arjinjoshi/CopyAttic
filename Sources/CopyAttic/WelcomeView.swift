import CopyAtticCore
import SwiftUI

struct WelcomeView: View {
    let model: AppModel
    @Bindable var preferences: Preferences
    let changeShortcut: (Shortcut) -> String?
    let finish: (_ opensAtLogin: Bool) -> Void
    @State private var opensAtLogin = true

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                Text("Everything you copy, kept in one place").font(.system(size: 22, weight: .semibold))
                Text("CopyAttic lives in your menu bar and remembers what you copy, newest first.")
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 34).padding(.bottom, 22)

            VStack(alignment: .leading, spacing: 18) {
                step("keyboard", "Open it with a shortcut", "Click the keys to choose your own.") {
                    ShortcutRecorder(shortcut: preferences.shortcut, onChange: changeShortcut)
                }
                step("hand.raised", "Let it see your clipboard", "macOS will ask. Choose Always Allow, or it asks again for every copy.") { EmptyView() }
                step("power", "Start when you log in", "So nothing you copy is missed.") {
                    Toggle("Start when you log in", isOn: $opensAtLogin).labelsHidden().toggleStyle(.switch)
                }
            }
            .padding(.horizontal, 34)

            Text("Copies stay on this Mac and are deleted after \(preferences.retention.rawValue) days. You can change that in Settings.")
                .font(.callout).foregroundStyle(.secondary).padding(.top, 22)
            Button { finish(opensAtLogin) } label: { Text("Start Keeping Copies").frame(width: 210) }
                .buttonStyle(.borderedProminent).foregroundStyle(Theme.ink).tint(Theme.lamp).controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 14).padding(.bottom, 28)
        }
        .frame(width: 540)
    }

    private func step(_ symbol: String, _ title: String, _ detail: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(Theme.accent).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            control()
        }
    }
}
