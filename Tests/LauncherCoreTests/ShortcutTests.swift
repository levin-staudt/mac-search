import Carbon.HIToolbox
import Foundation
import LauncherCore
import Testing

@Test func shortcutStorageAndLegacyPresets() throws {
    let suite = "local.mac-search.tests." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(Shortcut.load(from: defaults).title == "⌥ Leertaste")
    for (index, preset) in Shortcut.presets.enumerated() {
        defaults.set(index, forKey: "shortcut")
        #expect(Shortcut.load(from: defaults) == preset)
    }
    let choice = try #require(Shortcut(keyCode: UInt16(kVK_ANSI_J), modifiers: controlKey | optionKey, character: "j"))
    #expect(choice.title == "⌃⌥ J")
    choice.save(to: defaults)
    #expect(Shortcut.load(from: defaults) == choice)
    defaults.set(Data([0]), forKey: "shortcut")
    #expect(Shortcut.load(from: defaults) == Shortcut.presets.first)
}

@Test func shortcutValidation() {
    #expect(Shortcut(keyCode: 0, modifiers: 0, character: "a") == nil)
    #expect(Shortcut(keyCode: 0, modifiers: shiftKey, character: "A") == nil)
    #expect(Shortcut(keyCode: UInt16(kVK_Escape), modifiers: cmdKey, character: "") == nil)
    #expect(Shortcut(keyCode: UInt16(kVK_F13), modifiers: 0, character: "")?.title == "F13")
    #expect(Shortcut(keyCode: UInt16(kVK_Space), modifiers: optionKey, character: "") == Shortcut.presets.first)
    #expect(Shortcut(keyCode: UInt16(kVK_LeftArrow), modifiers: cmdKey | shiftKey, character: "")?.title == "⇧⌘ ←")
}
