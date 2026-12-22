import Carbon.HIToolbox
import Foundation

/// Carbon registers physical keys. The label is captured in the current keyboard layout.
public struct Shortcut: Hashable, Codable, Sendable {
    public let keyCode: UInt16
    public let modifiers: Int
    private let keyLabel: String

    public static let presets = [optionKey, controlKey | optionKey, shiftKey | cmdKey, controlKey | shiftKey].map {
        Shortcut(keyCode: UInt16(kVK_Space), modifiers: $0, character: " ")!
    }

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20
    ]
    private static let labels: [Int: String] = [
        kVK_Space: "Leertaste", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤"
    ]

    public init?(keyCode: UInt16, modifiers: Int, character: String) {
        let code = Int(keyCode)
        guard code < 128, code != kVK_Escape,
              modifiers & ~(controlKey | optionKey | shiftKey | cmdKey) == 0 else { return nil }
        if let index = Self.functionKeys.firstIndex(of: code) {
            keyLabel = "F\(index + 1)"
        } else {
            guard modifiers & (controlKey | optionKey | cmdKey) != 0 else { return nil }
            if let label = Self.labels[code] {
                keyLabel = label
            } else {
                guard character.count == 1, let first = character.first, !first.isWhitespace,
                      character.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
                keyLabel = character.uppercased().count == 1 ? character.uppercased() : character
            }
        }
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var title: String {
        let symbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            .compactMap { modifiers & $0.0 != 0 ? $0.1 : nil }.joined()
        return symbols.isEmpty ? keyLabel : symbols + " " + keyLabel
    }

    public static func load(from defaults: UserDefaults) -> Self {
        if let data = defaults.data(forKey: "shortcut"),
           let value = try? JSONDecoder().decode(Self.self, from: data),
           let checked = Self(keyCode: value.keyCode, modifiers: value.modifiers, character: value.keyLabel) {
            return checked
        }
        // Previous releases stored the preset index as an integer.
        let index = defaults.integer(forKey: "shortcut")
        return presets.indices.contains(index) ? presets[index] : presets[0]
    }

    public func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: "shortcut") }
    }
}
