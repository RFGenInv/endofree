import Combine
import Foundation

/// The hitter profile, persisted in `UserDefaults`.
@MainActor
final class ProfileStore: ObservableObject {
    @Published var hitter: HitterProfile { didSet { persist(hitter, key: Keys.hitter) } }

    private enum Keys {
        static let hitter = "hitterProfile"
    }

    init() {
        let defaults = UserDefaults.standard
        let decoder = JSONDecoder()
        hitter = defaults.data(forKey: Keys.hitter)
            .flatMap { try? decoder.decode(HitterProfile.self, from: $0) } ?? HitterProfile()
    }

    private func persist<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
