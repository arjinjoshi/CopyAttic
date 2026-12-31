import AppKit
import CopyAtticCore
import SwiftUI

/// Click it, then press the keys you want.
struct ShortcutRecorder: View {
    let shortcut: Shortcut
    /// Returns why the new shortcut was refused, or nil if it is now in use.
    let onChange: (Shortcut) -> String?

    @State private var isRecording = false
    @State private var problem: String?
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Button { isRecording ? stop() : start() } label: {
                HStack(spacing: 4) {
                    if isRecording {
                        Text("Press the new keys").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(shortcut.symbols.enumerated()), id: \.offset) { KeyCap(label: $0.element) }
                    }
                }
                .frame(minWidth: 130, minHeight: 20)
            }
            .overlay { if isRecording { RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.accent, lineWidth: 2) } }
            .accessibilityLabel(isRecording ? "Press the new shortcut" : "Shortcut \(shortcut.display). Click to change")
            if let problem { Text(problem).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        isRecording = true
        problem = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stop()
                return nil
            }
            var modifiers: Shortcut.Modifiers = []
            if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
            if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
            if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
            if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
            let characters = event.characters(byApplyingModifiers: [])
            guard let label = Shortcut.label(forKeyCode: UInt32(event.keyCode), characters: characters) else { return nil }
            problem = onChange(Shortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers, keyLabel: label))
            if problem == nil { stop() }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
    }
}
