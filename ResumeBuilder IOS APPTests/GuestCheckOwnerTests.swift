import SwiftUI
import XCTest
@testable import ResumeBuilder_IOS_APP

/// A free check made while signed out goes into an account only after the person
/// signed in there says it is theirs.
@MainActor
final class GuestCheckOwnerTests: XCTestCase {
    /// Where versions up to 1.6.4 kept the id. They reused it for every check.
    private let oldSessionKey = "anonymous_ats_session_id"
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
        XCTAssertEqual(GuestCheckRecord.load(), GuestCheckRecord())
    }

    func testNoBringsInNothingAndIsNotAskedAgain() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.notMine]

        await app.setSession(accountA)
        await app.convertAnonymousSessionIfNeeded()

        XCTAssertEqual(prompt.timesAsked, 1)
        XCTAssertEqual(sent, [])
        XCTAssertEqual(GuestCheckRecord.load(), GuestCheckRecord())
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
        XCTAssertEqual(confirmedChecks, [:])
    }

    /// B's own check must not take away what A already said yes to.
    func testAFailedTransferSurvivesTheNextPersonsCheck() async {
        app.storeAnonymousATSSessionId("check-a")
        prompt.answers = [.mine, .notMine]
        GuestCheckURLProtocol.convertStatus = 500
        await app.setSession(accountA)
        app.signOut()
        GuestCheckURLProtocol.reset()

        app.storeAnonymousATSSessionId("check-b")
        await app.setSession(accountB)
        XCTAssertEqual(prompt.timesAsked, 2)
        XCTAssertEqual(sent, [])

        app.signOut()
        await app.setSession(accountA)
        XCTAssertEqual(prompt.timesAsked, 2)
        XCTAssertEqual(sent, [.init(sessionId: "check-a", confirmedForUserId: "user-a", token: "Bearer token-a")])
        XCTAssertEqual(confirmedChecks, [:])
    }

    /// While a slow request runs, Home still offers the other person's résumé.
    func testTheQuestionIsAskedBeforeAnOlderTransferIsTriedAgain() async {
        app.storeAnonymousATSSessionId("check-a")
        prompt.answers = [.mine]
        GuestCheckURLProtocol.convertStatus = 500
        await app.setSession(accountA)
        app.signOut()
        GuestCheckURLProtocol.reset()
        app.storeAnonymousATSSessionId("check-b")
        prompt.holdsAnswer = true

        let signIn = Task { await app.setSession(accountA) }
        await prompt.waitUntilAsked(2)
        XCTAssertEqual(sent, [])
        prompt.answerHeld(.notMine)
        await signIn.value

        XCTAssertEqual(app.disownedGuestCheckCount, 1)
        XCTAssertEqual(sent.map(\.sessionId), ["check-a"])
    }

    func testAQuestionThatCouldNotBeShownDoesNotHoldBackAnOlderTransfer() async {
        app.storeAnonymousATSSessionId("check-a")
        prompt.answers = [.mine, .unanswered]
        GuestCheckURLProtocol.convertStatus = 500
        await app.setSession(accountA)
        app.signOut()
        GuestCheckURLProtocol.reset()
        app.storeAnonymousATSSessionId("check-b")

        await app.setSession(accountA)

        XCTAssertEqual(sent.map(\.sessionId), ["check-a"])
        XCTAssertEqual(savedCheck, "check-b")
    }

    /// A's request is still out when B signs in: B is asked at once, not after it.
    func testTheNextAccountIsAskedWhileAnOldRequestIsStillOut() async {
        app.storeAnonymousATSSessionId("check-a")
        prompt.answers = [.mine, .notMine]
        var askedDuringRequest = 0
        GuestCheckURLProtocol.onConvert = { [app, prompt, accountB] in
            guard let app, let prompt else { return }
            app.signOut()
            app.storeAnonymousATSSessionId("check-b")
            Task { @MainActor in
                await app.setSession(accountB)
            }
            askedDuringRequest = prompt.timesAsked
        }
        GuestCheckURLProtocol.holdsConvert = true

        let first = Task { await app.setSession(accountA) }
        await prompt.waitUntilAsked(2)
        XCTAssertEqual(askedDuringRequest, 1)
        XCTAssertFalse(GuestCheckURLProtocol.didAnswerConvert)
        GuestCheckURLProtocol.releaseConvert()
        await first.value

        XCTAssertEqual(app.disownedGuestCheckCount, 1)
        XCTAssertEqual(sent.map(\.sessionId), ["check-a"])
        XCTAssertEqual(GuestCheckRecord.load(), GuestCheckRecord())
    }

    func testBothAccountsKeepTheirOwnFailedTransfer() async {
        prompt.answers = [.mine, .mine]
        GuestCheckURLProtocol.convertStatus = 500
        app.storeAnonymousATSSessionId("check-a")
        await app.setSession(accountA)
        app.signOut()
        app.storeAnonymousATSSessionId("check-b")
        await app.setSession(accountB)
        XCTAssertEqual(confirmedChecks, ["user-a": ["check-a"], "user-b": ["check-b"]])
        XCTAssertEqual(sent.count, 2, "One try each, not a loop.")
        GuestCheckURLProtocol.reset()

        await app.convertAnonymousSessionIfNeeded()

        XCTAssertEqual(sent, [.init(sessionId: "check-b", confirmedForUserId: "user-b", token: "Bearer token-b")])
        XCTAssertEqual(confirmedChecks, ["user-a": ["check-a"]])
    }

    /// The yes and the check it is about are one saved value, so no crash can pair
    /// an old yes with a new check.
    func testAYesIsSavedTogetherWithItsCheck() async throws {
        app.storeAnonymousATSSessionId("check-a")
        prompt.answers = [.mine]
        GuestCheckURLProtocol.convertStatus = 500
        await app.setSession(accountA)
        app.signOut()
        app.storeAnonymousATSSessionId("check-b")

        let data = try XCTUnwrap(UserDefaults.standard.data(forKey: GuestCheckRecord.key))
        let record = try JSONDecoder().decode(GuestCheckRecord.self, from: data)
        XCTAssertEqual(record, GuestCheckRecord(waiting: "check-b", confirmed: ["user-a": ["check-a"]]))
    }

    // MARK: After an update from 1.6.4 or older

    /// The old version used one id for every check on the phone, so the server's
    /// newest check under it may be another person's.
    func testAnIdFromAnOlderVersionIsDroppedWithoutAskingOrSending() async {
        UserDefaults.standard.set("old-check", forKey: oldSessionKey)
        UserDefaults.standard.set(true, forKey: "anonymous_conversion_pending")

        let updated = makeApp(restoring: accountA)
        updated.bootstrap()
        await updated.convertAnonymousSessionIfNeeded()

        XCTAssertEqual(prompt.timesAsked, 0)
        XCTAssertEqual(sent, [])
        XCTAssertNil(UserDefaults.standard.object(forKey: oldSessionKey))
        XCTAssertNil(UserDefaults.standard.object(forKey: "anonymous_conversion_pending"))
    }

    // MARK: What Home still holds

    func testNoTellsHomeToDropTheOtherPersonsWorkAndYesDoesNot() async {
        app.storeAnonymousATSSessionId("check-1")
        app.hasUploadedResumeThisSession = true
        app.hasAddedJobThisSession = true
        prompt.answers = [.mine, .notMine]
        await app.setSession(accountA)
        XCTAssertEqual(app.disownedGuestCheckCount, 0)
        XCTAssertTrue(app.hasUploadedResumeThisSession)

        app.signOut()
        app.storeAnonymousATSSessionId("check-2")
        app.hasUploadedResumeThisSession = true
        app.hasAddedJobThisSession = true
        await app.setSession(accountB)
        XCTAssertEqual(app.disownedGuestCheckCount, 1)
        XCTAssertFalse(app.hasUploadedResumeThisSession)
        XCTAssertFalse(app.hasAddedJobThisSession)
    }

    /// The real tabs, signed in as someone who answers No.
    func testAnsweringNoEmptiesHome() async throws {
        let source = try makePDF()
        defer { try? FileManager.default.removeItem(at: source) }
        let model = TailorViewModel(track: { _ in }, apiClient: makeClient())
        model.cachePickedFile(url: source)
        model.jobDescription = longJob
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: MainTabViewV2(tailorViewModel: model).environment(app).environment(LocalizationManager.shared)
        )
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNotNil(model.selectedResumeURL)

        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.notMine]
        await app.setSession(accountB)

        for _ in 0..<50 where model.selectedResumeURL != nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNil(model.selectedResumeURL)
        XCTAssertEqual(model.jobDescription, "")
    }

    func testDroppingGuestWorkLeavesNothingToUpload() async throws {
        let source = try makePDF()
        defer { try? FileManager.default.removeItem(at: source) }
        var uploads = 0
        let model = TailorViewModel(uploader: { _, _, _, _ in
            uploads += 1
            throw URLError(.cancelled)
        }, track: { _ in }, apiClient: makeClient())
        model.cachePickedFile(url: source)
        model.jobDescription = longJob
        let kept = try XCTUnwrap(model.selectedResumeURL)
        model.recordGuestDiagnosis(try JSONDecoder().decode(ATSScoreResult.self, from: Data("{}".utf8)))
        XCTAssertEqual(model.postAuthStep, .continueToOptimize)

        model.dropGuestWork()

        XCTAssertNil(model.selectedResumeURL)
        XCTAssertNil(model.selectedResumeName)
        XCTAssertEqual(model.jobDescription, "")
        XCTAssertEqual(model.jobDescriptionURL, "")
        XCTAssertNil(model.atsResult)
        XCTAssertNotEqual(model.postAuthStep, .continueToOptimize)
        XCTAssertFalse(FileManager.default.fileExists(atPath: kept.path), "The app's own copy goes too.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "The person's file stays.")

        app.session = accountB
        await model.optimize(appState: app)
        XCTAssertEqual(uploads, 0)
    }

    /// The last gate: whatever happened before, nothing on Home is uploaded into an
    /// account while the check it came from has no answer, or after a no.
    func testHomeUploadsNothingUntilTheQuestionIsAnsweredYes() async throws {
        let source = try makePDF()
        defer { try? FileManager.default.removeItem(at: source) }
        for (answers, expected) in [([GuestCheckAnswer.unanswered], 0), ([.notMine], 0), ([.mine], 1)] {
            var uploads = 0
            let model = TailorViewModel(uploader: { _, _, _, _ in
                uploads += 1
                throw URLError(.cancelled)
            }, track: { _ in }, apiClient: makeClient())
            model.useLibraryResume(localURL: source, displayName: "resume.pdf")
            model.jobDescription = longJob
            app.session = accountB
            app.storeAnonymousATSSessionId("check-1")
            prompt.answers = answers

            await model.optimize(appState: app)

            XCTAssertEqual(uploads, expected, "\(answers)")
            XCTAssertNil(model.errorMessage)
            XCTAssertFalse(model.isOptimizing)
        }
    }

    func testDroppingGuestWorkKeepsAPersonsFileWithTheSameName() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let theirs = folder.appendingPathComponent("picked_resume.pdf")
        try Data("x".utf8).write(to: theirs)
        let model = TailorViewModel(track: { _ in }, apiClient: makeClient())
        model.useLibraryResume(localURL: theirs, displayName: "picked_resume.pdf")

        model.dropGuestWork()

        XCTAssertNil(model.selectedResumeURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: theirs.path))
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
        XCTAssertEqual(GuestCheckRecord.load(), GuestCheckRecord())
    }

    // MARK: Trying again

    func testAFailedTransferIsSentAgainAtLaunchWithoutAsking() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.mine]
        GuestCheckURLProtocol.convertStatus = 500
        await app.setSession(accountA)
        XCTAssertEqual(confirmedChecks, ["user-a": ["check-1"]])
        GuestCheckURLProtocol.reset()

        let relaunched = makeApp(restoring: accountA)
        relaunched.bootstrap()
        await relaunched.convertAnonymousSessionIfNeeded()

        XCTAssertEqual(prompt.timesAsked, 1)
        XCTAssertEqual(sent, [.init(sessionId: "check-1", confirmedForUserId: "user-a", token: "Bearer token-a")])
        XCTAssertEqual(GuestCheckRecord.load(), GuestCheckRecord())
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
        let pdf = try makePDF()
        defer { try? FileManager.default.removeItem(at: pdf) }
        let model = TailorViewModel(apiClient: makeClient())
        model.selectedResumeURL = pdf
        model.jobDescription = longJob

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
        XCTAssertEqual(GuestCheckRecord.load(), GuestCheckRecord())
    }

    func testACheckTheServerNoLongerHasIsForgotten() async {
        app.storeAnonymousATSSessionId("check-1")
        prompt.answers = [.mine]
        GuestCheckURLProtocol.convertStatus = 404

        await app.setSession(accountA)

        XCTAssertEqual(GuestCheckRecord.load(), GuestCheckRecord())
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
    private var savedCheck: String? { GuestCheckRecord.load().waiting }
    private var confirmedChecks: [String: [String]] { GuestCheckRecord.load().confirmed }
    private let longJob = String(repeating: "We need an engineer who ships software. ", count: 20)

    private func clearSavedCheck() {
        for key in [GuestCheckRecord.key, oldSessionKey, "anonymous_conversion_pending"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private func makePDF() throws -> URL {
        let pdf = FileManager.default.temporaryDirectory.appendingPathComponent("guest-check-\(UUID().uuidString).pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 600, height: 800)).writePDF(to: pdf) { context in
            context.beginPage()
            ("Test Person, engineer. " + String(repeating: "Built and shipped software. ", count: 20) as NSString)
                .draw(in: CGRect(x: 20, y: 20, width: 560, height: 700), withAttributes: nil)
        }
        return pdf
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
        guard holdsAnswer else {
            wakeWaiters()
            return answers.isEmpty ? .unanswered : answers.removeFirst()
        }
        return await withCheckedContinuation { continuation in
            held = continuation
            wakeWaiters()
        }
    }

    private func wakeWaiters() {
        let ready = waiters.filter { $0.count <= timesAsked }
        waiters.removeAll { $0.count <= timesAsked }
        ready.forEach { $0.continuation.resume() }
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

    /// Keeps the convert request unanswered until `releaseConvert()`.
    nonisolated(unsafe) static var holdsConvert = false
    nonisolated(unsafe) static var didAnswerConvert = false
    nonisolated(unsafe) private static var heldAnswer: (() -> Void)?
    static func releaseConvert() {
        let answer = lock.withLock { defer { heldAnswer = nil; holdsConvert = false }; return heldAnswer }
        answer?()
    }

    static var sent: [Sent] { lock.withLock { recorded } }
    static var checkSessionHeaders: [String?] { lock.withLock { checkHeaders } }
    static func reset() {
        lock.withLock {
            recorded = []
            checkHeaders = []
        }
        convertStatus = 200
        onConvert = nil
        holdsConvert = false
        didAnswerConvert = false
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
        if request.url?.path == "/api/public/convert-session" {
            let held = Self.lock.withLock {
                guard Self.holdsConvert else { return false }
                Self.heldAnswer = { [self] in respond(status) }
                return true
            }
            if held { return }
            Self.didAnswerConvert = true
        }
        respond(status)
    }

    private func respond(_ status: Int) {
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
