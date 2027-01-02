import XCTest
@testable import ResumeBuilder_IOS_APP

/// `check_result_ready` says how long the user waited for a check.
/// `optimization_started` to `optimization_completed` cannot: when a fit result
/// shows, the second event fires after the user has read it and accepted.
@MainActor
final class CheckResultTimingTests: XCTestCase {

    private static let fitResponse = #"{"success":true,"reviewId":"review-1","fit":{"currentScore":52}}"#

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
            response: Self.fitResponse,
            delay: .milliseconds(60),
            log: log
        )

        await model.optimize(appState: appState())

        let result = try XCTUnwrap(log.results.first)
        XCTAssertEqual(log.results.count, 1)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(result["duration_ms"].flatMap(Int.init)), 120)
    }

    /// The diagnosis screen still has to load its result, so the wait is not over.
    func testADirectOptimizationIsNotCounted() async {
        let log = TimingLog()
        let model = makeModel(response: #"{"success":true,"optimization_id":"opt-1"}"#, log: log)
        await model.optimize(appState: appState())
        XCTAssertEqual(model.optimizationId, "opt-1")
        XCTAssertTrue(log.results.isEmpty)
    }

    /// With no fit to show, the wait goes on through the apply, so the time here would be too short.
    func testAReviewWithNoResultScreenIsNotCounted() async {
        for uploadJSON in [
            #"{"success":true,"resumeId":"resume-1","jobDescriptionId":"job-1"}"#,
            #"{"success":true,"resumeId":"resume-1","jobDescriptionId":"job-1","reviewId":"review-1"}"#
        ] {
            let log = TimingLog()
            let model = makeModel(response: #"{"success":true,"reviewId":"review-1"}"#, uploadJSON: uploadJSON, log: log)
            await model.optimize(appState: appState())
            XCTAssertEqual(model.reviewId, "review-1")
            XCTAssertTrue(log.results.isEmpty)
        }
    }

    func testAReusedCheckIsNotCountedAgain() async {
        let log = TimingLog()
        let model = makeModel(response: Self.fitResponse, log: log)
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

    /// The answer arrives, but the user has already tapped Cancel. A retry then
    /// shows that answer at once, which is not a wait either.
    func testACancelledCheckIsNotCounted() async {
        let log = TimingLog()
        let model = makeModel(response: Self.fitResponse, log: log)
        let state = appState()
        let check = Task { await model.optimize(appState: state) }
        check.cancel()
        await check.value
        XCTAssertEqual(model.reviewId, "review-1", "the answer did arrive")
        XCTAssertTrue(log.results.isEmpty)

        await model.optimize(appState: state)
        XCTAssertEqual(model.reviewId, "review-1")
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
