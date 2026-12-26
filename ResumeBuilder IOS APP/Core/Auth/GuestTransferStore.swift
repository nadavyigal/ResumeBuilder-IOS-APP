import Foundation

/// A guest's work waiting to move to the account they signed in to.
///
/// Holds the guest's tokens because signing in overwrites the saved session,
/// and those tokens are the only proof that the work is theirs. Bound to one
/// account, so it can never reach the next person who signs in on this phone.
struct PendingGuestTransfer: Codable, Equatable, Sendable {
    let accountId: String
    let guestUserId: String
    var accessToken: String
    var refreshToken: String?
}

protocol GuestTransferStore: Sendable {
    func load() -> [PendingGuestTransfer]
    func save(_ items: [PendingGuestTransfer])
}

/// Tokens belong in the Keychain, never in UserDefaults.
struct KeychainGuestTransferStore: GuestTransferStore {
    private let service = "com.nadavyigal.resumebuilder.auth"
    private let account = "pending_guest_transfers"

    func load() -> [PendingGuestTransfer] {
        guard let data = KeychainStore.shared.read(service: service, account: account) else { return [] }
        return (try? JSONDecoder().decode([PendingGuestTransfer].self, from: data)) ?? []
    }

    func save(_ items: [PendingGuestTransfer]) {
        guard !items.isEmpty, let data = try? JSONEncoder().encode(items) else {
            KeychainStore.shared.remove(service: service, account: account)
            return
        }
        try? KeychainStore.shared.save(data, service: service, account: account)
    }
}
