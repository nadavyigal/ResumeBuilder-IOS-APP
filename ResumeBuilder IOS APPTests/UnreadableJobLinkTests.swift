import XCTest
@testable import ResumeBuilder_IOS_APP

/// A job link the server could not read used to leave Home on the link card with
/// a red banner. The way on is to paste the post, so Home opens that editor.
@MainActor
final class UnreadableJobLinkTests: XCTestCase {
    private let serverMessage = "We couldn't read that job link. Paste the job description text instead."
    private var fileURL: URL!

    override func setUp() async throws {
        fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("unreadable-link-\(UUID().uuidString).pdf")
        try Data("%PDF-1.4 resume".utf8).write(to: fileURL)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func modelFailing(with error: Error) -> TailorViewModel {
        let model = TailorViewModel(uploader: { _, _, _, _ in throw error }, track: { _ in })
        model.selectedResumeURL = fileURL
        model.selectedResumeName = "resume.pdf"
        model.jobDescriptionURL = "https://www.linkedin.com/jobs/view/4012345678"
        return model
    }

    private func signedIn() -> AppState {
        let state = AppState()
        state.session = AuthSession(accessToken: "token", refreshToken: nil, userId: "user-1", email: nil, isAnonymous: false)
        return state
    }

    func testUnreadableLinkAsksForThePostAndKeepsTheResume() async {
        let model = modelFailing(with: APIClientError.serverError(status: 422, message: serverMessage))
        await model.optimize(appState: signedIn())

        XCTAssertTrue(model.needsPastedJobDescription)
        XCTAssertEqual(model.errorMessage, "We couldn't read that job link. Paste the job post here instead.")
        XCTAssertEqual(model.selectedResumeName, "resume.pdf")
    }

    func testOtherFailuresDoNotAskForThePost() async {
        // Also a 422 from the same route: the résumé could not be read.
        let model = modelFailing(with: APIClientError.serverError(status: 422, message: "Could not read your file."))
        await model.optimize(appState: signedIn())

        XCTAssertFalse(model.needsPastedJobDescription)
        XCTAssertNotNil(model.errorMessage)
    }
}
