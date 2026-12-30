import XCTest
@testable import ResumeBuilder_IOS_APP

/// A free check made while signed out goes into an account only after the person
/// signed in there says it is theirs.
@MainActor
final class GuestCheckOwnerTests: XCTestCase {
    private let sessionKey = "anonymous_ats_session_id"
    private let accountA = AuthSession(accessToken: "token-a", refreshToken: nil, userId: "user-a", email: nil)
    private let accountB = AuthSession(accessToken: "token-b", refreshToken: nil, userId: "user-b", email: nil)
    private var prompt: PromptStub!
    private var app: AppState!

    override func setUp() async throws {
        clearSavedCheck()
        GuestCheckURLProtocol.reset()
        prompt = PromptStub()
        app = makeApp()
    }

    override func tearDown() async throws {
        clearSavedCheck()
        GuestCheckURLProtocol.reset()
        app = nil
        prompt = nil
    }

    // MARK: Yes and no

    func testYesBringsTheCheckInForTheSignedInAccount() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.mine]

        await app.setSession(accountA)

        XCTAssertEqual(prompt.timesAsked, 1)
        XCTAssertEqual(sent, [.init(sessionId: "check-1", confirmedForUserId: "user-a", token: "Bearer token-a")])
        XCTAssertNil(savedCheck)
    }

    func testNoBringsInNothingAndIsNotAskedAgain() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.notMine]

        await app.setSession(accountA)
        await app.convertAnonymousSessionIfNeeded()

        XCTAssertEqual(prompt.timesAsked, 1)
        XCTAssertEqual(sent, [])
        XCTAssertNil(savedCheck)
        XCTAssertNil(app.anonymousATSSessionId)
    }

    func testNoSavedCheckAsksNothing() async {
        await app.setSession(accountA)

        XCTAssertEqual(prompt.timesAsked, 0)
        XCTAssertEqual(sent, [])
    }

    func testAQuestionThatCouldNotBeShownSendsNothingAndIsAskedLater() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.unanswered, .mine]

        await app.setSession(accountA)
        XCTAssertEqual(sent, [])
        XCTAssertEqual(savedCheck, "check-1")

        await app.convertAnonymousSessionIfNeeded()
        XCTAssertEqual(sent.map(\.confirmedForUserId), ["user-a"])
    }

    func testLaunchAndSignInTogetherAskOnce() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.holdsAnswer = true

        let signIn = Task { await app.setSession(accountA) }
        await prompt.waitUntilAsked(1)
        await app.convertAnonymousSessionIfNeeded()
        prompt.answerHeld(.mine)
        await signIn.value

        XCTAssertEqual(prompt.timesAsked, 1)
        XCTAssertEqual(sent.count, 1)
    }

    // MARK: Two accounts on one phone

    func testTheSecondAccountIsNotOfferedACheckTheFirstOneTook() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.mine]

        await app.setSession(accountA)
        app.signOut()
        await app.setSession(accountB)

        XCTAssertEqual(prompt.timesAsked, 1)
        XCTAssertEqual(sent.map(\.confirmedForUserId), ["user-a"])
    }

    func testTheSecondAccountDoesNotGetTheFirstOnesCheckWhenItsTransferFailed() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.mine]
        GuestCheckURLProtocol.convertStatus = 500
        await app.setSession(accountA)
        app.signOut()
        GuestCheckURLProtocol.reset()

        await app.setSession(accountB)
        XCTAssertEqual(prompt.timesAsked, 1, "A already said the check is theirs.")
        XCTAssertEqual(sent, [])

        app.signOut()
        await app.setSession(accountA)
        XCTAssertEqual(prompt.timesAsked, 1)
        XCTAssertEqual(sent.map(\.confirmedForUserId), ["user-a"])
        XCTAssertNil(savedCheck)
    }

    func testAnAnswerGivenAfterTheAccountChangedIsNotUsed() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.holdsAnswer = true

        let firstSignIn = Task { await app.setSession(accountA) }
        await prompt.waitUntilAsked(1)
        app.signOut()
        await app.setSession(accountB)
        prompt.answerHeld(.mine)

        // B is asked for its own answer.
        await prompt.waitUntilAsked(2)
        XCTAssertEqual(sent, [])
        prompt.answerHeld(.notMine)
        await firstSignIn.value

        XCTAssertEqual(sent, [])
        XCTAssertNil(savedCheck)
    }

    // MARK: Trying again

    func testAFailedTransferIsSentAgainAtLaunchWithoutAsking() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.mine]
        GuestCheckURLProtocol.convertStatus = 500
        await app.setSession(accountA)
        XCTAssertEqual(savedCheck, "check-1")
        GuestCheckURLProtocol.reset()

        let relaunched = makeApp(restoring: accountA)
        relaunched.bootstrap()
        await relaunched.convertAnonymousSessionIfNeeded()

        XCTAssertEqual(prompt.timesAsked, 1)
        XCTAssertEqual(sent, [.init(sessionId: "check-1", confirmedForUserId: "user-a", token: "Bearer token-a")])
        XCTAssertNil(savedCheck)
    }

    func testANewCheckNeedsANewAnswer() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.mine, .notMine]
        GuestCheckURLProtocol.convertStatus = 500
        await app.setSession(accountA)
        app.signOut()
        GuestCheckURLProtocol.reset()

        // The server can answer a new check with the same id.
        app.storeAnonymousATSSessionId("check-1")
        await app.setSession(accountA)

        XCTAssertEqual(prompt.timesAsked, 2)
        XCTAssertEqual(sent, [])
    }

    /// A reused id would let A's yes bring in a check B started and cancelled.
    func testEveryFreeCheckAsksForItsOwnId() async throws {
        app.storeAnonymousATSSessionId("check-1")
        let pdf = FileManager.default.temporaryDirectory.appendingPathComponent("guest-check-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: pdf) }
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 600, height: 800)).writePDF(to: pdf) { context in
            context.beginPage()
            ("Test Person, engineer. " + String(repeating: "Built and shipped software. ", count: 20) as NSString)
                .draw(in: CGRect(x: 20, y: 20, width: 560, height: 700), withAttributes: nil)
        }
        let model = TailorViewModel(apiClient: makeClient())
        model.selectedResumeURL = pdf
        model.jobDescription = String(repeating: "We need an engineer who ships software. ", count: 20)

        await model.runFreeATS(appState: app)

        XCTAssertEqual(GuestCheckURLProtocol.checkSessionHeaders, [nil], model.errorMessage ?? "")
    }

    func testAnotherAccountThatSignsInDuringATransferIsAskedAboutANewCheck() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.mine, .notMine]
        GuestCheckURLProtocol.onConvert = { [app, accountB] in
            app?.signOut()
            app?.storeAnonymousATSSessionId("check-2")
            app?.session = accountB
        }

        await app.setSession(accountA)

        XCTAssertEqual(prompt.timesAsked, 2)
        XCTAssertEqual(sent.map(\.sessionId), ["check-1"])
        XCTAssertNil(savedCheck)
    }

    func testACheckTheServerNoLongerHasIsForgotten() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.mine]
        GuestCheckURLProtocol.convertStatus = 404

        await app.setSession(accountA)

        XCTAssertNil(savedCheck)
    }

    func testAGuestSessionIsNeverAskedAndNeverTakesTheCheck() async {
        app.storeAnonymousATSSessionId("check-1")
        app.session = AuthSession(accessToken: "guest", refreshToken: nil, userId: "guest-1", email: nil, isAnonymous: true)

        await app.convertAnonymousSessionIfNeeded()

        XCTAssertEqual(prompt.timesAsked, 0)
        XCTAssertEqual(sent, [])
        XCTAssertEqual(savedCheck, "check-1")
    }

    // MARK: Words

    func testTheQuestionIsTranslatedToHebrew() throws {
        let keys = [GuestCheckOwnerCard.question, GuestCheckOwnerCard.note, GuestCheckOwnerCard.yes, GuestCheckOwnerCard.no]
        let path = try XCTUnwrap(Bundle.main.path(forResource: "he", ofType: "lproj"))
        let hebrew = try XCTUnwrap(Bundle(path: path))
        XCTAssertEqual(keys.map { hebrew.localizedString(forKey: $0, value: nil, table: nil) }, [
            "הבדיקה שנעשתה במכשיר הזה היא שלכם?",
            "אם כן, נוסיף לחשבון הזה את קורות החיים ואת המשרה שנבדקו.",
            "כן, להוסיף לחשבון שלי",
            "לא, היא של מישהו אחר",
        ])
    }

    // MARK: Helpers

    private var sent: [GuestCheckURLProtocol.Sent] { GuestCheckURLProtocol.sent }
    private var savedCheck: String? { UserDefaults.standard.string(forKey: sessionKey) }

    private func clearSavedCheck() {
        UserDefaults.standard.removeObject(forKey: sessionKey)
        UserDefaults.standard.removeObject(forKey: AppState.guestCheckConfirmedUserKey)
    }

    private func makeApp(restoring session: AuthSession? = nil) -> AppState {
        AppState(
            optimizationHistoryService: EmptyHistory(),
            authClient: GuestCheckAuthClient(saved: session),
            apiClient: makeClient(),
            guestCheckPrompt: prompt
        )
    }

    private func makeClient() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GuestCheckURLProtocol.self]
        let session = URLSession(configuration: config)
        return APIClient(
            baseURL: URL(string: "https://example.test")!,
            session: session,
            longRunningSession: session,
            consentGate: .allowAll
        )
    }
}

@MainActor
private final class PromptStub: GuestCheckOwnerPrompting {
    var answers: [GuestCheckAnswer] = []
    var holdsAnswer = false
    private(set) var timesAsked = 0
    private var held: CheckedContinuation<GuestCheckAnswer, Never>?
    private var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func ask() async -> GuestCheckAnswer {
        timesAsked += 1
        guard holdsAnswer else { return answers.isEmpty ? .unanswered : answers.removeFirst() }
        return await withCheckedContinuation { continuation in
            held = continuation
            let ready = waiters.filter { $0.count <= timesAsked }
            waiters.removeAll { $0.count <= timesAsked }
            ready.forEach { $0.continuation.resume() }
        }
    }

    func waitUntilAsked(_ count: Int) async {
        guard timesAsked < count else { return }
        await withCheckedContinuation { waiters.append((count, $0)) }
    }

    func answerHeld(_ answer: GuestCheckAnswer) {
        held?.resume(returning: answer)
        held = nil
    }
}

private struct EmptyHistory: OptimizationHistoryServiceProtocol {
    func list(token: String) async throws -> [OptimizationHistoryItem] { [] }
    func delete(ids: [String], token: String) async throws -> BulkDeleteResponse { throw URLError(.unsupportedURL) }
}

private struct GuestCheckAuthClient: AuthClient {
    let saved: AuthSession?
    func restoreSession() -> AuthSession? { saved }
    func clearSession() {}
    func refreshSession(refreshToken: String) async throws -> AuthSession { throw URLError(.notConnectedToInternet) }
    func deleteAccount(accessToken: String) async throws {}
}

/// Records what reaches the convert route; every other route answers 500.
private final class GuestCheckURLProtocol: URLProtocol {
    struct Sent: Equatable {
        let sessionId: String?
        let confirmedForUserId: String?
        let token: String?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var recorded: [Sent] = []
    nonisolated(unsafe) private static var checkHeaders: [String?] = []
    nonisolated(unsafe) static var convertStatus = 200
    /// Runs on the main actor before the convert route answers.
    nonisolated(unsafe) static var onConvert: (@MainActor () -> Void)?

    static var sent: [Sent] { lock.withLock { recorded } }
    static var checkSessionHeaders: [String?] { lock.withLock { checkHeaders } }
    static func reset() {
        lock.withLock {
            recorded = []
            checkHeaders = []
        }
        convertStatus = 200
        onConvert = nil
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var status = 500
        if request.url?.path == "/api/public/ats-check" {
            let header = request.value(forHTTPHeaderField: "x-session-id")
            Self.lock.withLock { Self.checkHeaders.append(header) }
        }
        if request.url?.path == "/api/public/convert-session" {
            status = Self.convertStatus
            let body = (try? JSONSerialization.jsonObject(with: bodyData())) as? [String: String]
            Self.lock.withLock {
                Self.recorded.append(Sent(
                    sessionId: body?["sessionId"],
                    confirmedForUserId: body?["confirmedForUserId"],
                    token: request.value(forHTTPHeaderField: "Authorization")
                ))
            }
            if let onConvert = Self.onConvert {
                DispatchQueue.main.sync { MainActor.assumeIsolated { onConvert() } }
            }
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"success":true}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    /// URLSession hands a protocol the body as a stream.
    private func bodyData() -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { return data }
            data.append(buffer, count: count)
        }
    }
}
