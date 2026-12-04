import Foundation

public final class SettingsStore {
    private let defaults: UserDefaults
    private let key = "dropkit.settings.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> DropKitSettings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(DropKitSettings.self, from: data) else {
            return DropKitSettings()
        }
        return decoded
    }

    public func save(_ settings: DropKitSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: key)
        }
    }
}
