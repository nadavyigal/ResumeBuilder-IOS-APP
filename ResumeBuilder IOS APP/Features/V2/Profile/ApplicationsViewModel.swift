import Foundation
import Observation

@Observable
@MainActor
final class ApplicationsViewModel {
    var applications: [ApplicationItem] = []
    var isLoading = false
    var errorMessage: String?

    @ObservationIgnored private var loadGeneration = 0

    func load(_ fetch: () async throws -> [ApplicationItem]) async {
        guard !Task.isCancelled else { return }
        loadGeneration &+= 1
        let generation = loadGeneration
        isLoading = true
        errorMessage = nil
        defer {
            if loadGeneration == generation { isLoading = false }
        }

        do {
            let result = try await fetch()
            guard generation == loadGeneration, !Task.isCancelled else { return }
            applications = result
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    func application(withId id: String) -> ApplicationItem? {
        applications.first { $0.id == id }
    }
}
