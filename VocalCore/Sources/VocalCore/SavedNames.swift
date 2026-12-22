import Foundation

/// How the user's own sequences and scales are told apart from the presets and from each other.
public extension NoteSequence {
    /// "Sequence N" with the lowest number not taken by `saved`.
    static func untitled(besides saved: [NoteSequence]) -> NoteSequence {
        let names = Set(saved.map(\.name))
        var number = 1
        while names.contains("Sequence \(number)") { number += 1 }
        return NoteSequence(name: "Sequence \(number)")
    }

    /// An edit of a preset must not change the preset: it becomes the user's copy.
    func detachedFromPreset() -> NoteSequence {
        guard Self.presets.contains(where: { $0.id == id }) else { return self }
        var copy = self
        copy.id = UUID()
        copy.name += " (edited)"
        return copy
    }
}

public extension ScaleSet {
    /// The name of an unnamed set, which gets a number on saving.
    static let customName = "Custom"

    /// What to keep of an edited set: a copy if it was a preset, and a name that tells it apart.
    func asOwn(besides saved: [ScaleSet]) -> ScaleSet {
        var own = self
        if Self.presets.contains(where: { $0.id == own.id }) {
            own.id = UUID()
            if Self.presets.contains(where: { $0.name == own.name }) {
                own.name += " (edited)"
            }
        }
        if own.name == Self.customName {
            let prefix = Self.customName + " "
            let numbers = saved.filter { $0.id != own.id }.compactMap { set in
                set.name.hasPrefix(prefix) ? Int(set.name.dropFirst(prefix.count)) : nil
            }
            // An edited set keeps its number.
            let previous = saved.first { $0.id == own.id && $0.name.hasPrefix(prefix) }
            own.name = previous?.name ?? prefix + "\((numbers.max() ?? 0) + 1)"
        }
        return own
    }
}
