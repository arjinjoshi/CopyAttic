import Foundation
import Testing
@testable import CopyAtticCore

@Suite struct LogicTests {
    @Test func queueKeepsOrderAndRenumbers() {
        var queue = PasteQueue()
        [5, 9, 2].forEach { queue.toggle($0) }
        #expect(queue.position(of: 9) == 2)
        queue.toggle(9)
        #expect(queue.ids == [5, 2])
        #expect(queue.position(of: 2) == 2)
        #expect(queue.advance() == 2)
        #expect(queue.advance() == nil)
        #expect(queue.advance() == nil)
        #expect(queue.isEmpty)
    }

    @Test func standardShortcut() throws {
        #expect(Shortcut.standard.display == "⌃⌘V")
        #expect(Shortcut.standard.problem == nil)
        #expect(try JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(Shortcut.standard)) == .standard)
    }

    @Test func shortcutsThatBreakTypingAreRefused() {
        #expect(Shortcut(keyCode: 9, modifiers: [], keyLabel: "V").problem != nil)
        #expect(Shortcut(keyCode: 9, modifiers: .shift, keyLabel: "V").problem != nil)
        #expect(Shortcut(keyCode: 9, modifiers: .option, keyLabel: "V").problem != nil)
        #expect(Shortcut(keyCode: 9, modifiers: .command, keyLabel: "V").problem != nil)
        #expect(Shortcut(keyCode: 9, modifiers: [.command, .shift], keyLabel: "V").problem == nil)
    }

    @Test func keyLabels() {
        #expect(Shortcut.label(forKeyCode: 49, characters: " ") == "Space")
        #expect(Shortcut.label(forKeyCode: 9, characters: "v") == "V")
        #expect(Shortcut.label(forKeyCode: 200, characters: "") == nil)
    }

    @Test func retentionDefaultsToAMonth() {
        #expect(Retention.standard.rawValue == 30)
        #expect(Retention(rawValue: -4) == .never)
        #expect(Retention.days(0).rawValue == 1)
        #expect(Retention(rawValue: 999_999).rawValue == 3_650)
        #expect(Retention.never.cutoff(from: .now) == nil)
        #expect(Retention.presets.map(\.label) == ["After 1 day", "After 7 days", "After 1 month", "After 3 months", "Never"])
    }

    @Test func hexColours() {
        #expect(TextTools.hexColor(in: "#FF0000")?.red == 1)
        #expect(TextTools.hexColor(in: " #0f0 ")?.green == 1)
        #expect(TextTools.hexColor(in: "#11223380").map { Int(($0.alpha * 255).rounded()) } == 128)
        for other in ["FF0000", "#GG0000", "#12345", "#", "# heading"] { #expect(TextTools.hexColor(in: other) == nil) }
    }
}
