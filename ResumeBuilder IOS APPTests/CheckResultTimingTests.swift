import XCTest
@testable import ResumeBuilder_IOS_APP

/// `check_result_ready` says how long the user waited for a check.
/// `optimization_started` to `optimization_completed` cannot: on the review flow
/// the second event fires after the user has read the result and accepted it.
@MainActor
final class CheckResultTimingTests: XCTestCase {

    private var fileURL: URL!

    override func setUp() async throws {
        fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("check-timing-\(UUID().uuidString).pdf")
        try Data("%PDF-1.4 maya".utf8).write(to: fileURL)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func makeModel(
        response: String,
        uploadJSON: String = #"{"success":true,"resumeId":"resume-1","jobDescriptionId":"job-1"}"#,
        delay: Duration = .zero,
        log: TimingLog
    ) -> TailorViewModel {
        let model = TailorViewModel(
            optimizationService: TimingOptimizer(response: response, delay: delay),
            uploader: { _, _, _, _ in
                try? await Task.sleep(for: delay)
                return try JSONDecoder().decode(ResumeUploadResponse.self, from: Data(uploadJSON.utf8))
            },
            track: { log.events.append($0) },
            optimizationStillExists: { _, _ in true }
        )
        model.selectedResumeURL = fileURL
        model.selectedResumeName = "resume.pdf"
        model.jobDescriptionURL = "https://www.linkedin.com/jobs/view/4012345678"
        return model
    }

    private func appState() -> AppState {
        let state = AppState(authClient: TimingAuthClient())
        state.session = AuthSession(accessToken: "token", refreshToken: nil, userId: "user-1", email: nil, isAnonymous: false)
        return state
    }

    func testTheWaitCoversTheUploadAndTheCheck() async throws {
        let log = TimingLog()
        let model = makeModel(
            response: #"{"success":true,"reviewId":"review-1","fit":{"currentScore":52}}"#,
            delay: .milliseconds(60),
            log: log
        )

        await model.optimize(appState: appState())

        let result = try XCTUnwrap(log.results.first)
        XCTAssertEqual(log.results.count, 1)
        XCTAssertEqual(result["result"], "fit_check")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(result["duration_ms"].flatMap(Int.init)), 120)
    }

    func testResultNamesWhatTheUserSeesNext() async {
        for (response, expected) in [
            (#"{"success":true,"optimization_id":"opt-1"}"#, "diagnosis"),
            (#"{"success":true,"reviewId":"review-1"}"#, "apply_review")
        ] {
            let log = TimingLog()
            await makeModel(response: response, log: log).optimize(appState: appState())
            XCTAssertEqual(log.results.map { $0["result"] }, [expected])
        }
    }

    func testAReviewFromTheUploadIsCountedOnce() async {
        let log = TimingLog()
        let model = makeModel(
            response: "{}",
            uploadJSON: #"{"success":true,"reviewId":"review-9"}"#,
            log: log
        )
        await model.optimize(appState: appState())
        XCTAssertEqual(log.results.map { $0["result"] }, ["apply_review"])
    }

    func testAReusedCheckIsNotCountedAgain() async {
        let log = TimingLog()
        let model = makeModel(response: #"{"success":true,"reviewId":"review-1"}"#, log: log)
        let state = appState()
        await model.optimize(appState: state)
        await model.optimize(appState: state)
        XCTAssertEqual(log.results.count, 1)
    }

    func testACheckWithNoResultIsNotCounted() async {
        let log = TimingLog()
        let model = makeModel(response: #"{"success":false,"error":"No result"}"#, log: log)
        await model.optimize(appState: appState())
        XCTAssertNotNil(model.errorMessage)
        XCTAssertTrue(log.results.isEmpty)
    }

    /// The answer arrives, but the user has already tapped Cancel.
    func testACancelledCheckIsNotCounted() async {
        let log = TimingLog()
        let model = makeModel(response: #"{"success":true,"reviewId":"review-1"}"#, log: log)
        let state = appState()
        let check = Task { await model.optimize(appState: state) }
        check.cancel()
        await check.value
        XCTAssertTrue(log.results.isEmpty)
    }
}

@MainActor
private final class TimingLog {
    var events: [AnalyticsEvent] = []
    var results: [[String: String]] { events.filter { $0.name == "check_result_ready" }.map(\.properties) }
}

private struct TimingOptimizer: ResumeOptimizationServiceProtocol {
    let response: String
    let delay: Duration

    func optimize(resumeId: String, jobDescriptionId: String, token: String) async throws -> OptimizeResponse {
        // Ignores cancellation, like a server that had already answered.
        try? await Task.sleep(for: delay)
        return try JSONDecoder().decode(OptimizeResponse.self, from: Data(response.utf8))
    }

    func refineSection(_ request: RefineSectionRequest, token: String) async throws -> RefineSectionResponse {
        throw URLError(.unsupportedURL)
    }

    func applySectionRefine(_ request: RefineSectionApplyRequest, token: String) async throws -> Bool { false }
}

private final class TimingAuthClient: AuthClient, @unchecked Sendable {
    func restoreSession() -> AuthSession? { nil }
    func clearSession() {}
    func refreshSession(refreshToken: String) async throws -> AuthSession { throw URLError(.notConnectedToInternet) }
    func deleteAccount(accessToken: String) async throws {}
}
