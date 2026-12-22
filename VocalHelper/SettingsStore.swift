import Foundation
import VocalCore

/// Keeps the settings as one JSON string in `UserDefaults`.
struct SettingsStore {
    private let key = "trainerSettings"
    private let defaults = UserDefaults.standard

    /// Falls back to the defaults when nothing readable is stored.
    func load() -> TrainerSettings {
        guard let json = defaults.string(forKey: key),
              var settings = try? JSONDecoder().decode(TrainerSettings.self, from: Data(json.utf8))
        else { return TrainerSettings() }
        settings.normalize()
        // The signal limits have no controls, so a stored copy could only be an outdated default.
        settings.gate = SignalGate()
        return settings
    }

    func save(_ settings: TrainerSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: key)
    }
}
