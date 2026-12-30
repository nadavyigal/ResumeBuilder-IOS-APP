import Foundation

/// The free checks made on this device while signed out that are not in an account yet.
///
/// Saved as one value, so a yes can never be paired with a check it was not given for,
/// even if the app is killed halfway.
nonisolated struct GuestCheckRecord: Codable, Equatable, Sendable {
    /// The newest check nobody has answered for.
    var waiting: String?
    /// Checks an account's owner said are theirs, by user id, until the server has them.
    var confirmed: [String: [String]] = [:]

    static let key = "guest_checks_v2"

    /// Versions up to 1.6.4 reused one id for every check on the device, so the newest
    /// check under it may be another person's. It is dropped, never sent.
    private static let oldKeys = [
        "anonymous_ats_session_id", "anonymous_conversion_pending", "guest_check_confirmed_user_id",
    ]

    static func dropOldKeys(from defaults: UserDefaults = .standard) {
        oldKeys.forEach(defaults.removeObject(forKey:))
    }

    static func load(from defaults: UserDefaults = .standard) -> GuestCheckRecord {
        guard let data = defaults.data(forKey: key),
              let record = try? JSONDecoder().decode(GuestCheckRecord.self, from: data) else { return .init() }
        return record
    }

    func save(to defaults: UserDefaults = .standard) {
        guard self != GuestCheckRecord(), let data = try? JSONEncoder().encode(self) else {
            defaults.removeObject(forKey: Self.key)
            return
        }
        defaults.set(data, forKey: Self.key)
    }

    /// A finished check nobody has answered for. An earlier yes never covers it.
    mutating func add(_ checkId: String) {
        for userId in confirmed.keys { remove(checkId, for: userId) }
        waiting = checkId
    }

    /// The person signed in as `userId` said the waiting check is theirs.
    mutating func confirmWaiting(for userId: String) {
        guard let checkId = waiting else { return }
        confirmed[userId, default: []].append(checkId)
        waiting = nil
    }

    mutating func remove(_ checkId: String, for userId: String) {
        confirmed[userId]?.removeAll { $0 == checkId }
        if confirmed[userId]?.isEmpty == true { confirmed[userId] = nil }
    }
}
