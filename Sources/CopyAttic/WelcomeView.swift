import CopyAtticCore
import SwiftUI

/// Opens on first launch. What the app can't work without comes first, and nothing is saved until it is done.
struct WelcomeView: View {
    let model: AppModel
    @Bindable var preferences: Preferences
    let changeShortcut: (Shortcut) -> String?
    let finish: (_ opensAtLogin: Bool) -> Void
    @State private var opensAtLogin = true
    @State private var isAsking = false
    @State private var canPaste = PasteService.isAllowed
    @State private var askedToPaste = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                Text("Everything you copy, kept in one place").font(.system(size: 22, weight: .semibold))
                Text("CopyAttic lives in your menu bar and remembers what you copy, newest first.")
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 12).padding(.bottom, 22)

            VStack(alignment: .leading, spacing: 18) {
                step("hand.raised", "Let it see your clipboard", clipboardDetail) { clipboardControl }
                step("power", "Start when you log in", "So nothing you copy is missed.") {
                    Toggle("Start when you log in", isOn: $opensAtLogin).labelsHidden().toggleStyle(.switch)
                }
                step("cursorarrow.click", "Paste with one click", pasteDetail) { pasteControl }
                step("camera.viewfinder", "Keep your screenshots too", screenshotDetail) { screenshotControl }
                step("keyboard", "Open it with a shortcut", "Click the keys to choose your own.") {
                    ShortcutRecorder(shortcut: preferences.shortcut, onChange: changeShortcut)
                }
            }
            .padding(.horizontal, 34)

            Text("Everything stays on this Mac. Copies are deleted after \(preferences.retention.rawValue) days and screenshots after \(preferences.screenshotRetention.rawValue). You can change both in Settings.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 22).padding(.horizontal, 60)
            mainButton
                .buttonStyle(LampButtonStyle(height: 34))
                .keyboardShortcut(.defaultAction)
                .disabled(isAsking)
                .padding(.top, 14).padding(.bottom, 28)
        }
        .frame(width: 560)
        .tint(Theme.accent)
        .task {
            // Permissions are switched on in System Settings, which doesn't tell the app about it.
            while !Task.isCancelled {
                if !isAsking { model.refreshAccess() }
                canPaste = PasteService.isAllowed
                if canPaste, askedToPaste {
                    askedToPaste = false
                    preferences.pastesOnClick = true
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder private var mainButton: some View {
        switch model.access {
        case .notAsked: Button { askForClipboard() } label: { Text("Allow Clipboard Access").frame(width: 210) }
        case .denied: Button { SystemSettings.openClipboard() } label: { Text("Open System Settings").frame(width: 210) }
        case .allowed, .asksEveryTime: Button { finish(opensAtLogin) } label: { Text("Start Keeping Copies").frame(width: 210) }
        }
    }

    private func askForClipboard() {
        isAsking = true
        Task {
            await model.askForAccess()
            isAsking = false
        }
    }

    // MARK: Steps

    private var clipboardDetail: String {
        switch model.access {
        case .notAsked: "Needed to save what you copy. If macOS asks, choose Allow."
        case .allowed: "Copies can be saved."
        case .asksEveryTime: "macOS will ask about every copy. To stop that, set CopyAttic to Allow under Paste from Other Apps."
        case .denied: "Nothing can be saved yet. Set CopyAttic to Allow under Paste from Other Apps."
        }
    }

    @ViewBuilder private var clipboardControl: some View {
        switch model.access {
        case .notAsked: Text("Needed").font(.callout).foregroundStyle(.secondary)
        case .allowed: done
        case .asksEveryTime, .denied: Button("Open Settings\u{2026}") { SystemSettings.openClipboard() }
        }
    }

    private var pasteDetail: String {
        canPaste ? "Choosing an item pastes it into the app you\u{2019}re using."
            : "Optional. Pastes for you, using the Accessibility permission."
    }

    @ViewBuilder private var pasteControl: some View {
        if canPaste {
            Toggle("Paste with one click", isOn: $preferences.pastesOnClick).labelsHidden().toggleStyle(.switch)
        } else {
            Button(askedToPaste ? "Open Settings\u{2026}" : "Allow\u{2026}") {
                if askedToPaste { SystemSettings.openAccessibility() } else { PasteService.askToPaste() }
                askedToPaste = true
            }
        }
    }

    private var screenshotDetail: String {
        switch model.screenshots {
        case .needsFolder(let folder): "Optional. Your Mac saves them in \u{201C}\(folder)\u{201D}. Let CopyAttic look in that folder."
        case .on, .off: "New ones get their own tab."
        }
    }

    @ViewBuilder private var screenshotControl: some View {
        if case .on = model.screenshots { done } else { Button("Allow\u{2026}") { model.chooseScreenshotFolder() } }
    }

    private var done: some View {
        Label("On", systemImage: "checkmark.circle.fill").foregroundStyle(.green).fontWeight(.medium)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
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
        .animation(Motion.isReduced ? nil : Motion.list, value: model.access)
    }
}
