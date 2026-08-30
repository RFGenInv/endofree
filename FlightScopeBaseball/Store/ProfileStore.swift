import Foundation

/// The hitter profile and BLE profile, persisted in `UserDefaults`.
/// Both are small and read constantly, so they belong in defaults rather than
/// alongside the session history.
@MainActor
final class ProfileStore: ObservableObject {
    @Published var hitter: HitterProfile { didSet { persist(hitter, key: Keys.hitter) } }
    @Published var bleProfile: BLEProfile { didSet { persist(bleProfile, key: Keys.ble) } }

    private enum Keys {
        static let hitter = "hitterProfile"
        static let ble = "bleProfile"
    }

    init() {
        let defaults = UserDefaults.standard
        let decoder = JSONDecoder()
        hitter = defaults.data(forKey: Keys.hitter)
            .flatMap { try? decoder.decode(HitterProfile.self, from: $0) } ?? HitterProfile()
        bleProfile = defaults.data(forKey: Keys.ble)
            .flatMap { try? decoder.decode(BLEProfile.self, from: $0) } ?? .discovery
    }

    private func persist<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
