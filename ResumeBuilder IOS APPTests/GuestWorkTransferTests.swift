import XCTest
@testable import ResumeBuilder_IOS_APP

/// A guest works inside an anonymous Supabase session. Signing in returns a
/// different user id, so the finished résumé used to stay with the old one and
/// vanish from the app, right after "Create a free account so this never
/// disappears." These tests run the real `setSession` against a small backend
/// that remembers who owns the résumé.
@MainActor
final class GuestWorkTransferTests: XCTestCase {
    private let resumeId = "optimization-guest"
    private var backend: TransferBackend!
    private var store: MemoryTransferStore!
    private var auth: TransferAuthClient!

    override func setUp() async throws {
        clearDefaults()
        backend = TransferBackend(resumeId: resumeId, owner: "guest-1")
        TransferURLProtocol.backend = backend
        store = MemoryTransferStore()
        auth = TransferAuthClient()
    }

    override func tearDown() async throws {
        TransferURLProtocol.backend = nil
        clearDefaults()
    }

    func testGuestResumeIsStillOpenAfterSignIn() async {
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)

        await appState.setSession(account("account-1"))

        XCTAssertTrue(appState.isAuthenticated)
        XCTAssertEqual(appState.latestOptimizationId, resumeId)
        XCTAssertEqual(appState.latestOptimization?.id, resumeId)
        XCTAssertEqual(appState.optimizationRecoveryState, .ready)
        XCTAssertEqual(appState.reviewId(for: resumeId), "review-1", "The explanation of the changes must survive too")
        XCTAssertEqual(savedOwner, "account-1", "A relaunch reads the résumé only for its saved owner")
        XCTAssertEqual(store.waiting, 0)
        XCTAssertEqual(backend.transferCalls, [.init(account: "account-1-token", guest: freshToken("guest-1"))])
    }

    func testResumeNeverLeavesTheScreenWhileSigningIn() async {
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        var seenDuringTransfer: String?
        backend.onTransfer = { seenDuringTransfer = appState.latestOptimizationId }

        await appState.setSession(account("account-1"))

        XCTAssertEqual(seenDuringTransfer, resumeId)
    }

    func testFailedTransferIsRetriedOnTheNextLaunch() async {
        backend.transferStatus = 503
        let first = makeAppState()
        await signInAsGuestWithResume(first)
        await first.setSession(account("account-1"))

        XCTAssertTrue(first.isAuthenticated, "A failed move must not block signing in")
        XCTAssertNil(first.latestOptimizationId, "Not readable by the account yet")
        XCTAssertEqual(store.items.map(\.guestUserId), ["guest-1"])

        backend.transferStatus = 200
        let relaunched = makeAppState()
        relaunched.session = account("account-1")
        await relaunched.reconcileLatestOptimization()

        XCTAssertEqual(relaunched.latestOptimizationId, resumeId)
        XCTAssertEqual(relaunched.reviewId(for: resumeId), "review-1", "The explanation must come back too")
        XCTAssertEqual(store.waiting, 0)
    }

    /// The app can reach phones before the server route is live.
    func testAServerWithoutTheRouteKeepsTheWorkForLater() async {
        backend.transferStatus = 404
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        await appState.setSession(account("account-1"))
        XCTAssertEqual(store.items.count, 1)
    }

    func testPendingWorkNeverGoesToAnotherAccount() async {
        backend.transferStatus = 503
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        await appState.setSession(account("account-1"))
        appState.signOut()
        backend.transferStatus = 200
        backend.transferCalls = []

        await appState.setSession(account("account-2"))
        XCTAssertEqual(backend.transferCalls, [])
        XCTAssertNil(appState.latestOptimizationId)

        appState.signOut()
        await appState.setSession(account("account-1"))
        XCTAssertEqual(appState.latestOptimizationId, resumeId, "Signing back in brings the résumé back")
    }

    func testAnExpiredGuestTokenIsRefreshedFirst() async {
        auth.refreshed = AuthSession(
            accessToken: freshToken("guest-1"), refreshToken: "r2", userId: "guest-1", email: nil, isAnonymous: true
        )
        let appState = makeAppState()
        await signInAsGuestWithResume(appState, token: token("guest-1", expiresIn: -60))

        await appState.setSession(account("account-1"))

        XCTAssertEqual(backend.transferCalls.map(\.guest), [freshToken("guest-1")])
        XCTAssertEqual(appState.latestOptimizationId, resumeId)
        XCTAssertEqual(appState.session?.userId, "account-1")
    }

    func testWorkIsDroppedOnlyWhenTheServerRefusesForGood() async {
        for (status, kept) in [(400, 0), (403, 0), (408, 1), (401, 1), (429, 1), (500, 1)] {
            store.items = []
            backend.transferStatus = status
            let appState = makeAppState()
            await signInAsGuestWithResume(appState)
            await appState.setSession(account("account-1"))
            XCTAssertEqual(store.items.count, kept, "status \(status)")
        }
    }

    func testALateSignInCannotReplaceANewerOne() async {
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        backend.heldAccount = "account-1-token"
        let slow = Task { await appState.setSession(self.account("account-1")) }
        await backend.waitUntilHeld()

        await appState.setSession(account("account-2"))
        backend.release()
        await slow.value

        XCTAssertEqual(appState.session?.userId, "account-2")
    }

    /// Only the guest's own dead session can sign out during the move: the Sign
    /// Out and Delete rows need an account. The sign-in the person just made stands.
    func testADeadGuestSessionDoesNotCancelTheSignIn() async {
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        backend.heldAccount = "account-1-token"
        let signIn = Task { await appState.setSession(self.account("account-1")) }
        await backend.waitUntilHeld()
        appState.signOut()
        backend.release()
        await signIn.value
        XCTAssertEqual(appState.session?.userId, "account-1")
        XCTAssertEqual(auth.persisted.last?.userId, "account-1")
        XCTAssertEqual(appState.latestOptimizationId, resumeId)
    }

    /// Another account already took the work: it must not stay on this one's screen.
    func testNothingToMoveDoesNotKeepTheGuestResumeOnScreen() async {
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        backend.owner = "someone-else"
        backend.historyFails = true
        backend.transferBody = #"{"status":"nothing_to_transfer","optimizations":0}"#
        await appState.setSession(account("account-1"))
        XCTAssertNil(appState.latestOptimizationId)
        XCTAssertNil(savedOwner)
    }

    func testTheAccountIsWhatARelaunchRestores() async {
        // A guest token refresh can finish while the move is running and save
        // the guest over the account.
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        await appState.setSession(account("account-1"))
        XCTAssertEqual(auth.persisted.last?.userId, "account-1")
    }

    func testAKeychainThatCannotSaveStillMovesTheWork() async {
        store.canSave = false
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        await appState.setSession(account("account-1"))
        XCTAssertEqual(appState.latestOptimizationId, resumeId)
    }

    /// The phone's clock can be behind, so a token can look fresh here only.
    func testAGuestTokenTheServerCallsExpiredIsRefreshedOnce() async {
        auth.refreshed = AuthSession(
            accessToken: "fresh-guest", refreshToken: "r2", userId: "guest-1", email: nil, isAnonymous: true
        )
        backend.expiredGuestToken = freshToken("guest-1")
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        await appState.setSession(account("account-1"))
        XCTAssertEqual(backend.transferCalls.map(\.guest), [freshToken("guest-1"), "fresh-guest"])
        XCTAssertEqual(appState.latestOptimizationId, resumeId)
    }

    func testRetryRunsEvenWhenTheAccountAlreadyShowsAnOlderResume() async {
        backend.accountHistory = [historyItem("older", createdAt: "2026-01-01T08:00:00Z")]
        backend.transferStatus = 503
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        await appState.setSession(account("account-1"))
        XCTAssertEqual(appState.latestOptimizationId, "older")

        backend.transferStatus = 200
        await appState.reconcileLatestOptimization()

        XCTAssertEqual(appState.latestOptimizationId, resumeId)
    }

    func testTwoRetriesAtOnceSendOnce() async {
        backend.transferStatus = 503
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        await appState.setSession(account("account-1"))
        backend.transferStatus = 200
        backend.transferCalls = []
        backend.heldAccount = "account-1-token"

        let first = Task { await appState.reconcileLatestOptimization() }
        await backend.waitUntilHeld()
        await appState.reconcileLatestOptimization()
        backend.release()
        await first.value

        XCTAssertEqual(backend.transferCalls.count, 1)
        XCTAssertEqual(appState.latestOptimizationId, resumeId)
    }

    func testLaunchDoesNotWaitForPendingWork() async {
        store.items = [PendingGuestTransfer(
            accountId: "account-1", guestUserId: "guest-1", accessToken: freshToken("guest-1"),
            refreshToken: "r1", optimizationId: resumeId, reviewId: "review-1"
        )]
        auth.restored = account("account-1")
        backend.heldAccount = "account-1-token"
        let appState = makeAppState()

        await appState.bootstrapAndRefreshSession()

        XCTAssertTrue(appState.hasBootstrappedSession)
        await backend.waitUntilHeld()
        backend.release()
        await appState.pendingGuestWorkTask?.value
        XCTAssertEqual(appState.latestOptimizationId, resumeId)
    }

    func testAPageThatIsNotTheRouteDoesNotCountAsMoved() async {
        backend.transferBody = "<html>ok</html>"
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        await appState.setSession(account("account-1"))
        XCTAssertEqual(store.waiting, 1)
    }

    /// A check still running at sign-in saves its résumé under the guest a
    /// moment after the move, so the next launch looks once more.
    func testTheNextLaunchSweepsOnceMoreThenForgetsTheGuest() async {
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        await appState.setSession(account("account-1"))
        await appState.reconcileLatestOptimization()
        XCTAssertEqual(backend.transferCalls.count, 1)

        auth.restored = account("account-1")
        backend.onTransfer = { [backend, self] in
            backend!.accountHistory = [historyItem("late", createdAt: "2027-01-01T08:00:00Z")]
        }
        let relaunched = makeAppState()
        await relaunched.bootstrapAndRefreshSession()
        await relaunched.pendingGuestWorkTask?.value

        XCTAssertEqual(backend.transferCalls.count, 2)
        XCTAssertEqual(relaunched.latestOptimizationId, "late", "Work the last look finds must show at once")
        XCTAssertEqual(store.items, [])
    }

    func testSwitchingBetweenRealAccountsMovesNothing() async {
        let appState = makeAppState()
        appState.session = account("account-1")
        appState.latestOptimizationId = resumeId

        await appState.setSession(account("account-2"))

        XCTAssertEqual(backend.transferCalls, [])
        XCTAssertEqual(store.items, [])
        XCTAssertNil(appState.latestOptimizationId)
    }

    func testDeletingTheAccountForgetsPendingWork() async throws {
        backend.transferStatus = 503
        let appState = makeAppState()
        await signInAsGuestWithResume(appState)
        await appState.setSession(account("account-1"))
        XCTAssertEqual(store.items.count, 1)

        try await appState.deleteAccount()

        XCTAssertEqual(store.items, [])
    }

    // MARK: - Helpers

    private func makeAppState() -> AppState {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TransferURLProtocol.self]
        let client = APIClient(baseURL: URL(string: "https://example.test")!, session: URLSession(configuration: config))
        return AppState(
            optimizationHistoryService: TransferHistory(backend: backend),
            authClient: auth,
            apiClient: client,
            guestTransferStore: store
        )
    }

    private func signInAsGuestWithResume(_ appState: AppState, token: String? = nil) async {
        appState.session = AuthSession(
            accessToken: token ?? freshToken("guest-1"), refreshToken: "r1",
            userId: "guest-1", email: nil, isAnonymous: true
        )
        backend.owner = "guest-1"
        appState.latestOptimizationId = resumeId
        appState.rememberReviewId("review-1", for: resumeId)
    }

    private func historyItem(_ id: String, createdAt: String) -> OptimizationHistoryItem {
        OptimizationHistoryItem(
            id: id, createdAt: createdAt, jobTitle: nil, company: nil, matchScorePercent: 70, status: "completed"
        )
    }

    private func account(_ id: String) -> AuthSession {
        AuthSession(accessToken: "\(id)-token", refreshToken: "r", userId: id, email: nil, isAnonymous: false)
    }

    private func freshToken(_ id: String) -> String { token(id, expiresIn: 1_000_000_000) }

    private func token(_ id: String, expiresIn seconds: Int) -> String {
        // A fixed far future keeps equal tokens equal.
        let exp = seconds > 0 ? 9_999_999_999 : Int(Date().timeIntervalSince1970) + seconds
        let payload = Data(#"{"sub":"\#(id)","exp":\#(exp)}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        return "e30.\(payload).sig"
    }

    private var savedOwner: String? {
        UserDefaults.standard.dictionary(forKey: AppState.latestOptimizationKey)?["owner"] as? String
    }

    private func clearDefaults() {
        for key in [AppState.latestOptimizationKey, AppState.optimizationReviewIdsKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

private final class MemoryTransferStore: GuestTransferStore, @unchecked Sendable {
    var items: [PendingGuestTransfer] = []
    var canSave = true
    /// Not moved yet. A moved one stays for one last sweep at the next launch.
    var waiting: Int { items.filter { !$0.isMoved }.count }
    func load() -> [PendingGuestTransfer] { items }
    func save(_ items: [PendingGuestTransfer]) { if canSave { self.items = items } }
}

private final class TransferBackend: @unchecked Sendable {
    struct Call: Equatable { let account: String; let guest: String }
    let resumeId: String
    var owner: String
    var transferStatus = 200
    var transferCalls: [Call] = []
    var transferBody = #"{"status":"transferred","optimizations":1}"#
    var expiredGuestToken: String?
    var historyFails = false
    var accountHistory: [OptimizationHistoryItem] = []
    var onTransfer: (@MainActor () -> Void)?

    /// Holds this account's transfer until `release()`.
    var heldAccount: String?
    private let held = AsyncStream<Void>.makeStream()
    private let released = AsyncStream<Void>.makeStream()
    func waitUntilHeld() async { for await _ in held.stream { return } }
    func release() { heldAccount = nil; released.continuation.yield() }
    func holdIfNeeded(_ account: String) async {
        guard account == heldAccount else { return }
        held.continuation.yield()
        for await _ in released.stream { return }
    }

    init(resumeId: String, owner: String) {
        self.resumeId = resumeId
        self.owner = owner
    }
}

private struct TransferHistory: OptimizationHistoryServiceProtocol {
    let backend: TransferBackend
    func list(token: String) async throws -> [OptimizationHistoryItem] {
        if backend.historyFails { throw URLError(.timedOut) }
        // The server's row security: an account reads only its own rows.
        guard token == "\(backend.owner)-token" else { return backend.accountHistory }
        return backend.accountHistory + [OptimizationHistoryItem(
            id: backend.resumeId, createdAt: "2026-12-26T08:00:00Z", jobTitle: nil,
            company: nil, matchScorePercent: 82, status: "completed"
        )]
    }

    func delete(ids: [String], token: String) async throws -> BulkDeleteResponse {
        throw URLError(.unsupportedURL)
    }
}

private final class TransferURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var backend: TransferBackend?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let backend = Self.backend, request.url?.path == "/api/v1/guest-work/transfer" else {
            return reply(200, #"{"balance":3,"transactions":[]}"#)
        }
        let bearer = (request.value(forHTTPHeaderField: "Authorization") ?? "").replacingOccurrences(of: "Bearer ", with: "")
        let body = request.httpBodyStream.map(Self.read) ?? request.httpBody ?? Data()
        let guest = (try? JSONSerialization.jsonObject(with: body) as? [String: String])?["guestToken"] ?? ""
        backend.transferCalls.append(.init(account: bearer, guest: guest))
        nonisolated(unsafe) let this = self
        Task { @MainActor in
            backend.onTransfer?()
            await backend.holdIfNeeded(bearer)
            if guest == backend.expiredGuestToken { return this.reply(410, #"{"error":"guest_session_expired"}"#) }
            if backend.transferStatus == 200, !backend.transferBody.contains("nothing") { backend.owner = bearer.replacingOccurrences(of: "-token", with: "") }
            this.reply(backend.transferStatus, backend.transferBody)
        }
    }

    private func reply(_ status: Int, _ json: String) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

private final class TransferAuthClient: AuthClient, @unchecked Sendable {
    var refreshed: AuthSession?
    var restored: AuthSession?
    var persisted: [AuthSession] = []
    func persistRefreshedSession(_ session: AuthSession) { persisted.append(session) }
    func restoreSession() -> AuthSession? { restored }
    func clearSession() {}
    func deleteAccount(accessToken: String) async throws {}
    func refreshSession(refreshToken: String) async throws -> AuthSession {
        guard let refreshed else { throw URLError(.notConnectedToInternet) }
        return refreshed
    }
}
