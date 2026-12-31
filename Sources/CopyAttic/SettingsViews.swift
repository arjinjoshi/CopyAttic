import AppKit
import CopyAtticCore
import SwiftUI
import UniformTypeIdentifiers

struct GeneralSettings: View {
    @Bindable var model: AppModel
    @Bindable var preferences: Preferences
    let changeShortcut: (Shortcut) -> String?
    @State private var opensAtLogin = LoginItem.isOn
    @State private var loginProblem: String?
    @State private var canPaste = PasteService.isAllowed

    var body: some View {
        Form {
            Section {
                LabeledContent("Open CopyAttic") { ShortcutRecorder(shortcut: preferences.shortcut, onChange: changeShortcut) }
                Toggle("Start at login", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, on in
                        guard on != LoginItem.isOn else { return }
                        loginProblem = LoginItem.set(on)
                    }
                if let loginProblem { Text(loginProblem).font(.callout).foregroundStyle(.red) }
            }
            Section {
                Toggle(isOn: $preferences.pastesOnClick) {
                    Text("Paste straight away")
                    Text("Choosing an item pastes it into the app you\u{2019}re using, instead of only copying it.")
                }
                .onChange(of: preferences.pastesOnClick) { _, on in if on, !canPaste { PasteService.askToPaste() } }
                if preferences.pastesOnClick, !canPaste {
                    HStack {
                        Label("Needs the Accessibility permission. Until then, items are only copied.", systemImage: "hand.raised")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Allow\u{2026}") { SystemSettings.openAccessibility() }
                    }
                }
                Toggle(isOn: $preferences.alwaysPlainText) {
                    Text("Always use plain text")
                    Text("Drops fonts, colours and links from copied text.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 330)
        .task {
            while !Task.isCancelled {
                canPaste = PasteService.isAllowed
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

struct HistorySettings: View {
    @Bindable var model: AppModel
    @Bindable var preferences: Preferences

    var body: some View {
        Form {
            Section {
                RetentionPicker(title: "Delete copies automatically", shelf: .copies, presets: Retention.presets,
                                model: model, retention: $preferences.retention)
                Text("Pinned items are always kept.").font(.callout).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Save copied images", isOn: $preferences.savesImages)
                LabeledContent("Saved now", value: "\(Format.count(model.stats.itemCount, "item", "items")), \(Format.size(model.stats.bytesOnDisk))")
                HStack {
                    Spacer()
                    Button("Delete Everything\u{2026}", role: .destructive) { model.confirmDeleteAll() }
                        .disabled(model.stats.itemCount == 0)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 330)
        .onAppear { model.reload() }
    }
}

struct ScreenshotSettings: View {
    @Bindable var model: AppModel
    @Bindable var preferences: Preferences

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { preferences.savesScreenshots }, set: { model.setSavesScreenshots($0) })) {
                    Text("Save screenshots")
                    Text("New ones get their own tab in CopyAttic, ready to copy and paste.")
                }
                switch model.screenshots {
                case .off: EmptyView()
                case .on(let folder):
                    LabeledContent("Folder") { Label(folder, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                case .needsFolder(let folder):
                    HStack {
                        Label("Your Mac saves them in \u{201C}\(folder)\u{201D}. CopyAttic needs your OK to look there.", systemImage: "hand.raised")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Allow\u{2026}") { model.chooseScreenshotFolder() }
                    }
                }
            }
            Section {
                RetentionPicker(title: "Delete screenshots automatically", shelf: .screenshots, presets: Retention.screenshotPresets,
                                model: model, retention: $preferences.screenshotRetention)
                Text("Pinned screenshots are always kept. Only CopyAttic\u{2019}s own copy is deleted, never the file in your folder.")
                    .font(.callout).foregroundStyle(.secondary)
                LabeledContent("Saved now") {
                    HStack(spacing: 12) {
                        Text(Format.count(model.stats.screenshotCount, "screenshot", "screenshots"))
                        Button("Clear Screenshots\u{2026}", role: .destructive) { model.confirmClearScreenshots() }
                            .disabled(model.stats.screenshotCount == 0)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 330)
        .onAppear {
            model.refreshScreenshots()
            model.reload()
        }
    }
}

/// How long one part of the history is kept: a few common choices, or any number of days.
private struct RetentionPicker: View {
    let title: String
    let shelf: ClipShelf
    let presets: [Retention]
    let model: AppModel
    @Binding var retention: Retention
    @State private var choice = 0
    @State private var customDays = 30
    @State private var isCustom = false
    @State private var pending: Retention?
    @State private var pendingCount = 0

    private static let custom = -1

    var body: some View {
        Picker(title, selection: $choice) {
            ForEach(presets, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
            Text("After a number of days").tag(Self.custom)
        }
        .onChange(of: choice) { _, new in
            isCustom = new == Self.custom
            propose(isCustom ? .days(customDays) : Retention(rawValue: new))
        }
        .onAppear { readBack() }
        .confirmationDialog("Delete \(shelf == .copies ? Format.count(pendingCount, "copy", "copies") : Format.count(pendingCount, "screenshot", "screenshots")) now?",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { cancel() } }), presenting: pending) { retention in
            Button("Delete and Change", role: .destructive) { apply(retention) }
            Button("Cancel", role: .cancel) { cancel() }
        } message: { _ in
            Text("Everything older than the limit you chose goes. Pinned items stay.")
        }
        if isCustom {
            LabeledContent("Days to keep") {
                HStack {
                    TextField("", value: $customDays, format: .number).frame(width: 60).multilineTextAlignment(.trailing)
                        .onSubmit { propose(.days(customDays)) }
                    Stepper("", value: $customDays, in: 1...3_650).labelsHidden()
                        .onChange(of: customDays) { propose(.days(customDays)) }
                }
            }
        }
    }

    /// A shorter limit deletes older copies at once, so it asks first.
    private func propose(_ new: Retention) {
        guard new != retention else { return }
        Task {
            let count = (try? await model.store.countExpired(new, of: shelf)) ?? 0
            if count == 0 { apply(new) } else {
                pendingCount = count
                pending = new
            }
        }
    }

    private func apply(_ new: Retention) {
        pending = nil
        retention = new
        Task { await model.pruneNow() }
    }

    private func cancel() {
        guard pending != nil else { return }
        pending = nil
        readBack()
    }

    private func readBack() {
        let days = retention.rawValue
        isCustom = !presets.contains(retention)
        customDays = days == 0 ? 30 : days
        choice = isCustom ? Self.custom : days
    }
}

struct PrivacySettings: View {
    @Bindable var model: AppModel
    @Bindable var preferences: Preferences
    @State private var selection: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("Clipboard access") {
                    switch model.access {
                    case .allowed: Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    case .notAsked: Button("Allow\u{2026}") { Task { await model.askForAccess() } }
                    case .asksEveryTime: Button("Asks every time. Set to Allow\u{2026}") { SystemSettings.openClipboard() }
                    case .denied: Button("Blocked. Fix in System Settings\u{2026}") { SystemSettings.openClipboard() }
                    }
                }
                Text("Everything stays on this Mac. CopyAttic has no way to connect to the internet, and it skips anything a password manager marks as private.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Never save copies from") {
                List(preferences.excludedApps, selection: $selection) { app in
                    HStack {
                        Image(nsImage: Icons.app(app.id) ?? NSWorkspace.shared.icon(for: .applicationBundle)).resizable().frame(width: 20, height: 20)
                        Text(app.name)
                        Spacer()
                        if Icons.app(app.id) == nil { Text("Not installed").font(.caption).foregroundStyle(.tertiary) }
                    }
                }
                .frame(height: 170)
                HStack {
                    Button("Add App\u{2026}", action: add)
                    Button("Remove") {
                        preferences.excludedApps.removeAll { $0.id == selection }
                        model.applyExclusions()
                    }
                    .disabled(selection == nil)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 440)
        .onAppear { model.refreshAccess() }
    }

    private func add() {
        let picker = NSOpenPanel()
        picker.directoryURL = URL(filePath: "/Applications")
        picker.allowedContentTypes = [.applicationBundle]
        picker.prompt = "Never Save From"
        guard picker.runModal() == .OK, let url = picker.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        guard !preferences.excludedApps.contains(where: { $0.id == id }) else { return }
        preferences.excludedApps.append(ExcludedApp(id: id, name: url.deletingPathExtension().lastPathComponent))
        model.applyExclusions()
    }
}

struct AboutSettings: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 104, height: 104)
            Text("CopyAttic").font(.system(size: 24, weight: .semibold))
            Text("Version \(AppInfo.version)").foregroundStyle(.secondary)
            Text("Made by \(AppInfo.developer)").padding(.top, 4)
            HStack(spacing: 18) {
                Link("GitHub", destination: AppInfo.home)
                Link("Terms", destination: AppInfo.terms)
                Link("Privacy", destination: AppInfo.privacy)
            }
            .padding(.top, 4)
            Text("Free and open source under the MIT licence").font(.callout).foregroundStyle(.secondary)
        }
        .frame(width: 520, height: 330)
    }
}
