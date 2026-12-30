import XCTest
@testable import ResumeBuilder_IOS_APP

@MainActor
final class OptimizedResumeViewModelTests: XCTestCase {

    // MARK: - Story 6 saved-resume continuity

    func testSecondJobRequestPreservesPreviousOptimizationAndCarriesSavedResume() {
        let optimizationId = "previous-opt"
        let saved = SavedResume(
            id: "saved-previous",
            filename: "resume.pdf",
            displayName: "Product Resume",
            createdAt: "2026-07-18T12:00:00Z",
            sizeBytes: 42_000
        )
        let appState = AppState()
        appState.latestOptimizationId = optimizationId
        appState.rememberSavedResume(saved, for: optimizationId)
        defer {
            UserDefaults.standard.removeObject(forKey: AppState.latestOptimizationKey)
            UserDefaults.standard.removeObject(forKey: AppState.savedResumeRecordsKey)
        }

        appState.requestSecondJob(from: optimizationId)

        XCTAssertEqual(appState.latestOptimizationId, optimizationId)
        XCTAssertEqual(appState.pendingSecondJobRequest?.previousOptimizationId, optimizationId)
        XCTAssertEqual(appState.pendingSecondJobRequest?.savedResume, saved)
    }

    func testSaveOptimizedResumePersistsLiveResponseForRelaunch() async throws {
        let optimizationId = "story-6-\(UUID().uuidString)"
        let saved = SavedResume(
            id: "saved-1",
            filename: "resume.pdf",
            displayName: "Optimized Resume",
            createdAt: "2026-07-14T12:00:00Z",
            sizeBytes: 42_000
        )
        let service = Story6ResumeLibrarySpy(results: [.success(saved)])
        let appState = AppState()
        appState.session = AuthSession(accessToken: "tok", refreshToken: nil, userId: "user-1", email: nil)
        defer { UserDefaults.standard.removeObject(forKey: AppState.savedResumeRecordsKey) }
        let vm = OptimizedResumeViewModel(
            optimizationId: optimizationId,
            sections: [OptimizedResumeSection(id: "s1", type: .summary, body: "Grounded summary", status: "optimized")],
            optimizationService: MockResumeOptimizationService(),
            libraryService: service
        )

        await vm.saveOptimizedResume(appState: appState)

        XCTAssertEqual(vm.savedResumeState, .saved(saved))
        XCTAssertEqual(appState.savedResumeRecord(for: optimizationId)?.resume, saved)

        let relaunched = AppState()
        relaunched.bootstrap()
        XCTAssertEqual(relaunched.savedResumeRecord(for: optimizationId)?.resume, saved)
    }

    func testFailedSaveKeepsPreviewAndCanRetry() async {
        let saved = SavedResume(id: "saved-2", filename: "resume.pdf", displayName: "Optimized Resume", createdAt: "2026-07-14T12:00:00Z", sizeBytes: nil)
        let service = Story6ResumeLibrarySpy(results: [.failure(URLError(.notConnectedToInternet)), .success(saved)])
        let appState = AppState()
        appState.session = AuthSession(accessToken: "tok", refreshToken: nil, userId: "user-1", email: nil)
        defer { UserDefaults.standard.removeObject(forKey: AppState.savedResumeRecordsKey) }
        let section = OptimizedResumeSection(id: "s1", type: .summary, body: "Still visible", status: "optimized")
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-retry",
            sections: [section],
            optimizationService: MockResumeOptimizationService(),
            libraryService: service
        )

        await vm.saveOptimizedResume(appState: appState)
        guard case .failed = vm.savedResumeState else { return XCTFail("Expected retryable failure") }
        XCTAssertEqual(vm.sections.count, 1)
        XCTAssertEqual(vm.sections.first?.body, section.body)

        await vm.saveOptimizedResume(appState: appState)
        XCTAssertEqual(vm.savedResumeState, .saved(saved))
        XCTAssertEqual(vm.sections.count, 1)
        XCTAssertEqual(vm.sections.first?.body, section.body)
    }

    func testPDFValidationRequiresExtractableTextLayer() throws {
        XCTAssertThrowsError(
            try PDFDownloadValidator.validatePDFData(Data("%PDF-1.4\n%header-only".utf8), statusCode: 200)
        )
    }

    // MARK: - loadSections

    func testLoadSectionsIsNoOpWhenSectionsAlreadyPresent() async {
        let existing = OptimizedResumeSection(id: "s1", type: .summary, body: "Existing", status: "optimized")
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-1",
            sections: [existing],
            optimizationService: MockResumeOptimizationService()
        )
        // token is nil → guard fails, but sections are non-empty → guard fails first
        await vm.loadSections(token: "tok")
        XCTAssertEqual(vm.sections.count, 1, "Should not overwrite existing sections")
    }

    func testLoadSectionsIsNoOpWithNilToken() async {
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-1",
            optimizationService: MockResumeOptimizationService()
        )
        XCTAssertTrue(vm.sections.isEmpty)
        await vm.loadSections(token: nil)
        // Guard exits early — no network call, no error
        XCTAssertNil(vm.errorMessage)
    }

    func testLoadSectionsIsNoOpWithNilOptimizationId() async {
        let vm = OptimizedResumeViewModel(
            optimizationId: nil,
            optimizationService: MockResumeOptimizationService()
        )
        await vm.loadSections(token: "tok")
        XCTAssertNil(vm.errorMessage)
    }

    // MARK: - plainTextResume

    func testPlainTextResumeJoinsSections() async {
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-1",
            sections: [
                OptimizedResumeSection(id: "s1", type: .summary, body: "Great engineer.", status: "optimized"),
                OptimizedResumeSection(id: "s2", type: .skills, body: "Swift, iOS", status: "optimized"),
            ],
            optimizationService: MockResumeOptimizationService()
        )
        let text = vm.plainTextResume
        XCTAssertTrue(text.contains("SUMMARY"))
        XCTAssertTrue(text.contains("Great engineer."))
        XCTAssertTrue(text.contains("SKILLS"))
        XCTAssertTrue(text.contains("Swift, iOS"))
    }

    func testDownloadPDFWithNilTokenAndContentReturnsLocalPDF() async throws {
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-guest-export",
            sections: [
                OptimizedResumeSection(id: "s1", type: .summary, body: "Great engineer.", status: "optimized"),
            ],
            contact: ResumeContact(
                name: "Guest User",
                email: "guest@example.com",
                phone: nil,
                location: nil,
                title: nil,
                linkedin: nil,
                portfolio: nil
            ),
            optimizationService: MockResumeOptimizationService()
        )

        let url = try await vm.downloadPDF(token: nil)
        defer { try? FileManager.default.removeItem(at: url) }

        let data = try Data(contentsOf: url)
        XCTAssertEqual(data.prefix(5), Data("%PDF-".utf8))
        XCTAssertNoThrow(try PDFDownloadValidator.validatePDFData(data, statusCode: 200))
    }

    func testDownloadPDFWithNilTokenAndNoContentThrowsInvalidResponse() async {
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-guest-empty",
            optimizationService: MockResumeOptimizationService()
        )

        do {
            _ = try await vm.downloadPDF(token: nil)
            XCTFail("Expected invalidResponse when a guest has no loaded sections or contact")
        } catch APIClientError.invalidResponse {
            // expected: nothing to export yet, not an auth failure
        } catch {
            XCTFail("Expected APIClientError.invalidResponse, got \(error)")
        }
    }

    func testLocalResumePDFExporterWritesValidPDFData() async throws {
        let url = try LocalResumePDFExporter.exportPDF(
            sections: [
                OptimizedResumeSection(id: "s1", type: .summary, body: "Great engineer.", status: "optimized"),
                OptimizedResumeSection(id: "s2", type: .skills, body: "Swift, iOS", status: "optimized"),
            ],
            contact: ResumeContact(
                name: "Alex Resume",
                email: "alex@example.com",
                phone: nil,
                location: "Tel Aviv",
                title: "iOS Engineer",
                linkedin: nil,
                portfolio: nil
            ),
            optimizationId: "opt-local-test"
        )
        defer { try? FileManager.default.removeItem(at: url) }

        let data = try Data(contentsOf: url)
        XCTAssertEqual(data.prefix(5), Data("%PDF-".utf8))
        XCTAssertGreaterThan(data.count, 100)
        XCTAssertNoThrow(try PDFDownloadValidator.validatePDFData(data, statusCode: 200))
    }

    // MARK: - rejectRefine

    func testRejectRefineClearsPendingState() async {
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-1",
            optimizationService: MockResumeOptimizationService()
        )
        vm.pendingRefine = (original: "old", suggested: "new")
        vm.activeSectionId = "s1"
        vm.rejectRefine()
        XCTAssertNil(vm.pendingRefine)
        XCTAssertNil(vm.activeSectionId)
    }

    // MARK: - manual edits

    func testSaveManualEditPersistsAndUpdatesSectionBody() async {
        let optimizationService = ManualEditOptimizationSpy(applyResult: true)
        let existing = OptimizedResumeSection(id: "s1", type: .summary, body: "Old body", status: "optimized")
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-1",
            sections: [existing],
            optimizationService: optimizationService,
            analysisService: ManualEditAnalysisSpy()
        )

        await vm.saveManualEdit(sectionId: "s1", newText: "New body", token: "tok")

        XCTAssertEqual(optimizationService.appliedRequests.count, 1)
        XCTAssertEqual(optimizationService.appliedRequests.first?.selection.sectionId, "s1")
        XCTAssertEqual(optimizationService.appliedRequests.first?.selection.field, "summary")
        XCTAssertEqual(optimizationService.appliedRequests.first?.selection.text, "Old body")
        XCTAssertEqual(optimizationService.appliedRequests.first?.optimizationId, "opt-1")
        XCTAssertEqual(optimizationService.appliedRequests.first?.suggestion, "New body")
        XCTAssertEqual(vm.sections.first?.body, "New body")
        XCTAssertEqual(vm.sections.first?.status, "edited")
        XCTAssertNil(vm.errorMessage)
    }

    func testSaveManualEditFailureLeavesBodyUnchangedAndSetsError() async {
        let optimizationService = ManualEditOptimizationSpy(error: APIClientError.invalidResponse)
        let existing = OptimizedResumeSection(id: "s1", type: .summary, body: "Old body", status: "optimized")
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-1",
            sections: [existing],
            optimizationService: optimizationService,
            analysisService: ManualEditAnalysisSpy()
        )

        await vm.saveManualEdit(sectionId: "s1", newText: "New body", token: "tok")

        XCTAssertEqual(vm.sections.first?.body, "Old body")
        XCTAssertEqual(vm.sections.first?.status, "optimized")
        XCTAssertNotNil(vm.errorMessage)
    }

    func testSaveManualEditServerRejectLeavesBodyUnchangedAndSetsError() async {
        let optimizationService = ManualEditOptimizationSpy(applyResult: false)
        let existing = OptimizedResumeSection(id: "s1", type: .summary, body: "Old body", status: "optimized")
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-1",
            sections: [existing],
            optimizationService: optimizationService,
            analysisService: ManualEditAnalysisSpy()
        )

        await vm.saveManualEdit(sectionId: "s1", newText: "New body", token: "tok")

        XCTAssertEqual(vm.sections.first?.body, "Old body")
        XCTAssertEqual(vm.sections.first?.status, "optimized")
        XCTAssertNotNil(vm.errorMessage)
    }

    func testRescanATSUpdatesHeadlineScores() async {
        let analysisService = ManualEditAnalysisSpy(
            rescanResponse: ATSRescanResponse(success: true, optimizedScore: 91, originalScore: 72)
        )
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-1",
            atsScoreBefore: 70,
            atsScoreAfter: 80,
            optimizationService: MockResumeOptimizationService(),
            analysisService: analysisService
        )

        await vm.rescanATS(token: "tok")

        XCTAssertEqual(analysisService.rescannedOptimizationIds, ["opt-1"])

        // The baseline does NOT move, and this assertion is the point of the
        // test rather than an incidental detail.
        //
        // It previously expected 72 — the rescan's fresh reading of the same
        // untouched original. That is what let a real journey on 2026-07-27
        // start at 39 and later show 29: nothing the user did changed the
        // original resume, but its score changed under them anyway. A rescan
        // may update what the optimization is worth; it may never restate where
        // the user began (WP-45 D8).
        XCTAssertEqual(vm.atsScoreBefore, 70, "the starting score must survive a rescan")
        XCTAssertEqual(vm.atsScoreAfter, 91)
        XCTAssertNil(vm.errorMessage)
    }

    func testRescanAdoptsAnOriginalScoreOnlyWhenThereIsNoBaselineYet() async {
        let analysisService = ManualEditAnalysisSpy(
            rescanResponse: ATSRescanResponse(success: true, optimizedScore: 91, originalScore: 72)
        )
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-1",
            atsScoreAfter: 80,
            optimizationService: MockResumeOptimizationService(),
            analysisService: analysisService
        )

        await vm.rescanATS(token: "tok")

        // Nothing to protect on the first measurement of a journey.
        XCTAssertEqual(vm.atsScoreBefore, 72)
    }

    func testImproveATSRunsExpertWorkflowAndRefreshesScore() async {
        let optimizationId = "fit-improvement-\(UUID().uuidString)"
        let analysisService = ManualEditAnalysisSpy(
            rescanResponse: ATSRescanResponse(success: true, optimizedScore: 88, originalScore: 61)
        )
        let expertService = SubmitExpertWorkflowSpy()
        let appState = AppState()
        appState.session = AuthSession(accessToken: "tok", refreshToken: nil, userId: "user-1", email: nil)
        defer { UserDefaults.standard.removeObject(forKey: AppState.completedATSImprovementIdsKey) }
        let detail = try! JSONDecoder().decode(OptimizationDetailDTO.self, from: Data("""
        {
          "sections": [{"id":"skills","type":"skills","content":"Swift, SwiftUI","status":"improved"}],
          "ats_score_before": 61,
          "ats_score_after": 88
        }
        """.utf8))
        let vm = OptimizedResumeViewModel(
            optimizationId: optimizationId,
            sections: [OptimizedResumeSection(id: "skills", type: .skills, body: "Swift", status: "optimized")],
            atsScoreBefore: 61,
            atsScoreAfter: 72,
            optimizationService: MockResumeOptimizationService(),
            analysisService: analysisService,
            expertService: expertService,
            detailLoader: { _, _ in detail }
        )

        await vm.improveATS(token: "tok", appState: appState)

        XCTAssertEqual(expertService.runTypes, [.atsOptimizationReport])
        XCTAssertEqual(expertService.appliedRunIds, ["run-1"])
        XCTAssertEqual(expertService.appliedWorkflowTypes, [.atsOptimizationReport])
        XCTAssertEqual(analysisService.rescannedOptimizationIds, [optimizationId])
        XCTAssertEqual(vm.atsScoreBefore, 61)
        // The forced detail reload is authoritative for the saved resume, so
        // the projected 72 is replaced by the stored 88.
        XCTAssertEqual(vm.atsScoreAfter, 88)
        XCTAssertEqual(vm.atsScoreAfterExpert, 88)
        XCTAssertEqual(vm.currentATSScore, 88)
        XCTAssertEqual(vm.currentFitStage, .expert)
        XCTAssertEqual(appState.resumePreviewRefreshToken, 1)
        XCTAssertTrue(vm.hasCompletedATSImprovement)
        XCTAssertTrue(appState.hasCompletedATSImprovement(for: optimizationId))
        XCTAssertEqual(vm.sections.first?.body, "Swift, SwiftUI")
        XCTAssertEqual(vm.atsUpliftMessage, "Done. Your résumé and score are updated.")

        await vm.improveATS(token: "tok", appState: appState)

        XCTAssertEqual(expertService.runTypes, [.atsOptimizationReport], "a completed fit improvement must not run twice")
    }

    func testImproveATSShowsRefreshFailureOnlyAsAnError() async {
        let optimizationId = "fit-refresh-failure-\(UUID().uuidString)"
        let analysisService = ManualEditAnalysisSpy(
            rescanResponse: ATSRescanResponse(success: true, optimizedScore: 88, originalScore: 61)
        )
        let expertService = SubmitExpertWorkflowSpy()
        let appState = AppState()
        appState.session = AuthSession(accessToken: "tok", refreshToken: nil, userId: "user-1", email: nil)
        defer { UserDefaults.standard.removeObject(forKey: AppState.completedATSImprovementIdsKey) }
        let vm = OptimizedResumeViewModel(
            optimizationId: optimizationId,
            sections: [OptimizedResumeSection(id: "skills", type: .skills, body: "Swift", status: "optimized")],
            atsScoreBefore: 61,
            atsScoreAfter: 72,
            optimizationService: MockResumeOptimizationService(),
            analysisService: analysisService,
            expertService: expertService,
            detailLoader: { _, _ in throw URLError(.cannotLoadFromNetwork) }
        )

        await vm.improveATS(token: "tok", appState: appState)

        XCTAssertTrue(vm.hasCompletedATSImprovement)
        XCTAssertEqual(
            vm.errorMessage,
            "Fit improvement was applied, but the resume preview could not refresh. Reopen Optimized to load the saved result."
        )
        XCTAssertEqual(
            vm.atsUpliftMessage,
            "Done. Your score is updated."
        )
        XCTAssertNotEqual(vm.atsUpliftMessage, vm.errorMessage)
    }

    func testOptimizationDetailReplacesProjectedAfterScoreWithStoredResumeScore() throws {
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-1",
            atsScoreBefore: 43,
            atsScoreAfter: 57,
            optimizationService: MockResumeOptimizationService()
        )
        let detail = try JSONDecoder().decode(OptimizationDetailDTO.self, from: Data("""
        {
          "sections": [{"id":"experience","type":"experience","content":"Role • Company\\n• Full content","status":"optimized"}],
          "ats_score_before": 43,
          "ats_score_after": 64,
          "ats_improvement_applied": true
        }
        """.utf8))

        vm.apply(detail: detail)

        XCTAssertEqual(vm.atsScoreBefore, 43)
        XCTAssertEqual(vm.atsScoreAfter, 64)
        XCTAssertEqual(vm.currentATSScore, 64)
        XCTAssertTrue(vm.hasCompletedATSImprovement)
        XCTAssertTrue(vm.sections.first?.body.contains("Full content") == true)
    }

    func testCompletedFitImprovementPersistsAcrossRelaunch() {
        defer { UserDefaults.standard.removeObject(forKey: AppState.completedATSImprovementIdsKey) }
        let firstLaunch = AppState()
        firstLaunch.markATSImprovementComplete(for: "opt-persisted")

        let relaunched = AppState()
        relaunched.bootstrap()
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-persisted",
            optimizationService: MockResumeOptimizationService()
        )
        vm.restoreATSImprovementState(appState: relaunched)

        XCTAssertTrue(vm.hasCompletedATSImprovement)
        XCTAssertTrue(relaunched.hasCompletedATSImprovement(for: "  opt-persisted\n"))
        XCTAssertEqual(vm.atsUpliftMessage, "Done. Your score is updated.")
    }

    func testATSInsightsExplainLowScoreAndExposeActions() {
        let vm = OptimizedResumeViewModel(
            optimizationId: "opt-1",
            atsScoreBefore: 18,
            atsScoreAfter: 35,
            optimizationService: MockResumeOptimizationService()
        )
        vm.atsBlockers = [
            ATSOptimizationBlocker(
                id: "kw",
                category: "keywords",
                title: "Missing 7 required keywords",
                suggestedAction: "Add the role-specific cloud and partner ecosystem terms where truthful.",
                estimatedGain: 12,
                severity: "high"
            ),
            ATSOptimizationBlocker(
                id: "metrics",
                category: "experience",
                title: "Experience lacks measurable outcomes",
                suggestedAction: "Add revenue, pipeline, or team-size metrics to the strongest bullets.",
                estimatedGain: 9,
                severity: "medium"
            ),
        ]

        XCTAssertEqual(vm.currentATSScore, 35)
        XCTAssertEqual(vm.atsScoreDelta, 17)
        XCTAssertEqual(vm.atsStatusLabel, "Low")
        XCTAssertTrue(vm.atsLowScoreExplanation?.contains("missing 7 required keywords") == true)
        XCTAssertEqual(vm.atsInsightRows.count, 4)
        XCTAssertTrue(vm.atsInsightRows.contains { $0.id == "skills" && $0.reason.contains("keywords") })
        XCTAssertEqual(vm.atsRecommendedActions.first, "Add the role-specific cloud and partner ecosystem terms where truthful.")
    }

    // MARK: - submit package

    func testApplicationCreateRequestBodyUsesBackendFieldNames() {
        let body = ApplicationCreateRequestBody.build(
            jobTitle: "iOS Engineer",
            companyName: "Acme",
            sourceURL: "https://example.com/job",
            status: "saved",
            optimizationId: "opt-1"
        )

        XCTAssertEqual(body["job_title"] as? String, "iOS Engineer")
        XCTAssertEqual(body["company_name"] as? String, "Acme")
        XCTAssertEqual(body["source_url"] as? String, "https://example.com/job")
        XCTAssertEqual(body["job_url"] as? String, "https://example.com/job")
        XCTAssertEqual(body["status"] as? String, "saved")
        XCTAssertEqual(body["optimization_id"] as? String, "opt-1")
    }

    func testApplicationCreateEnvelopeDecodesNestedApplication() throws {
        let json = """
        {
          "success": true,
          "application": {
            "id": "app-1",
            "job_title": "iOS Engineer",
            "company_name": "Acme",
            "status": "applied",
            "optimization_id": "opt-1"
          }
        }
        """

        let envelope = try JSONDecoder().decode(ApplicationCreateEnvelope.self, from: Data(json.utf8))

        XCTAssertEqual(envelope.application.id, "app-1")
        XCTAssertEqual(envelope.application.jobTitle, "iOS Engineer")
        XCTAssertEqual(envelope.application.companyName, "Acme")
        XCTAssertEqual(envelope.application.status, "applied")
        XCTAssertEqual(envelope.application.optimizationId, "opt-1")
    }

    func testOptimizeRequestBodyUsesStrongFaithfulMode() {
        let body = OptimizeRequestBody.build(resumeId: "resume-1", jobDescriptionId: "job-1")

        XCTAssertEqual(body["resumeId"] as? String, "resume-1")
        XCTAssertEqual(body["jobDescriptionId"] as? String, "job-1")
        XCTAssertEqual(body["optimization_mode"] as? String, "strong_faithful")
        let profile = body["quality_profile"] as? [String: Any]
        XCTAssertEqual(profile?["rewrite_depth"] as? String, "substantial")
        XCTAssertEqual(profile?["fact_policy"] as? String, "preserve_user_facts")
        XCTAssertEqual(profile?["require_major_section_improvements"] as? Bool, true)
    }

    func testOptimizationDetailDecodesATSBlockersAndApplicationContext() throws {
        let json = """
        {
          "sections": [],
          "job_title": "iOS Engineer",
          "company": "Acme",
          "ats_score_before": 52,
          "ats_score_after": 78,
          "job_url": "https://example.com/job",
          "application_id": "app-1",
          "ats_blockers": [
            {
              "id": "kw",
              "category": "keywords",
              "title": "Missing required cloud terms",
              "suggested_action": "Add AWS and CI/CD where truthful.",
              "estimated_gain": 8,
              "severity": "high"
            }
          ]
        }
        """

        let detail = try JSONDecoder().decode(OptimizationDetailDTO.self, from: Data(json.utf8))

        XCTAssertEqual(detail.jobTitle, "iOS Engineer")
        XCTAssertEqual(detail.jobUrl, "https://example.com/job")
        XCTAssertEqual(detail.applicationId, "app-1")
        XCTAssertEqual(detail.atsBlockers.count, 1)
        XCTAssertEqual(detail.atsBlockers.first?.category, "keywords")
        XCTAssertEqual(detail.atsBlockers.first?.estimatedGain, 8)
    }

    func testApplicationDetailEnvelopeDecodesEmbeddedCoverLetterReport() throws {
        let json = """
        {
          "success": true,
          "application": {
            "id": "app-1",
            "job_title": "iOS Engineer",
            "company_name": "Acme",
            "status": "applied",
            "optimization_id": "opt-1"
          },
          "expert_reports": [
            {
              "id": "report-1",
              "run_id": "run-1",
              "report_title": "Cover Letter",
              "workflow_type": "cover_letter_architect",
              "output_json": {
                "cover_letter_variants": [
                  { "letter": "Dear Hiring Manager,\\nI am excited to apply." }
                ]
              }
            }
          ]
        }
        """

        let envelope = try JSONDecoder().decode(ApplicationDetailEnvelope.self, from: Data(json.utf8))

        XCTAssertEqual(envelope.expertReports.count, 1)
        XCTAssertEqual(envelope.expertReports.first?.runId, "run-1")
        XCTAssertEqual(envelope.expertReports.first?.coverLetterText, "Dear Hiring Manager,\nI am excited to apply.")
    }

    func testApplicationItemDecodesJobURLFromSubmitPackageExtraction() throws {
        let json = """
        {
          "id": "app-1",
          "job_title": "iOS Engineer",
          "company_name": "Acme",
          "optimization_id": "opt-1",
          "job_extraction": {
            "submit_package": {
              "job_url": "https://www.linkedin.com/jobs/view/123",
              "cover_letter_text": "Dear team",
              "screening_answers": []
            }
          }
        }
        """

        let item = try JSONDecoder().decode(ApplicationItem.self, from: Data(json.utf8))

        XCTAssertEqual(item.sourceURL, "https://www.linkedin.com/jobs/view/123")
        XCTAssertEqual(item.jobExtraction?["submit_package"]?["cover_letter_text"]?.stringValue, "Dear team")
    }

    func testApplicationExpertReportsEnvelopeDecodesBackendAliases() throws {
        let json = """
        {
          "success": true,
          "expert_reports": [
            {
              "id": "report-1",
              "run_id": "run-1",
              "report_title": "Interview Prep",
              "workflow_type": "screening_answer_studio",
              "output_json": {
                "screening_answers": [
                  {
                    "question": "Why this company?",
                    "answer": "Because the role matches my partner strategy background."
                  }
                ]
              }
            }
          ]
        }
        """

        let envelope = try JSONDecoder().decode(ApplicationExpertReportsEnvelope.self, from: Data(json.utf8))

        XCTAssertEqual(envelope.reports.count, 1)
        XCTAssertEqual(envelope.reports.first?.workflowType, "screening_answer_studio")
        XCTAssertEqual(envelope.reports.first?.runId, "run-1")
    }

    func testSaveApplicationSheetHasFormOnFirstPresentationAndFreshIdentityOnReopen() {
        let provider = SubmitResumeProviderSpy(pdfURL: URL(fileURLWithPath: "/unused.pdf"))
        func makeItem() -> SubmitApplicationViewModel {
            SubmitApplicationViewModel(
                resumeProvider: provider,
                applicationService: SubmitApplicationTrackingSpy(),
                expertService: SubmitExpertWorkflowSpy()
            )
        }
        let first = makeItem()
        XCTAssertTrue(first.canSubmit)
        XCTAssertNil(first.package)
        XCTAssertEqual(first.jobTitle, "Existing Role")
        XCTAssertEqual(first.companyName, "Existing Co")
        first.jobTitle = "Unsaved edit"
        let reopened = makeItem()
        XCTAssertNotEqual(first.id, reopened.id)
        XCTAssertEqual(reopened.jobTitle, "Existing Role")
        XCTAssertEqual(provider.downloadCalls, 0)
    }

    func testSubmitApplicationPackageGeneratesDraftBeforeSavingToMe() async throws {
        let resumeURL = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(UUID().uuidString).pdf")
        try Data("%PDF phase 2".utf8).write(to: resumeURL)
        defer { try? FileManager.default.removeItem(at: resumeURL) }

        let resumeProvider = SubmitResumeProviderSpy(pdfURL: resumeURL)
        let applicationService = SubmitApplicationTrackingSpy()
        let expertService = SubmitExpertWorkflowSpy()
        let vm = SubmitApplicationViewModel(
            resumeProvider: resumeProvider,
            applicationService: applicationService,
            expertService: expertService
        )
        vm.jobTitle = "iOS Engineer"
        vm.companyName = "Acme"
        vm.sourceURLString = "https://example.com/job"
        vm.coverLetterContext = "Mention SwiftUI."

        await vm.submit(token: "tok")

        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(resumeProvider.downloadCalls, 1)
        XCTAssertEqual(applicationService.createdRequests.count, 0)
        XCTAssertEqual(applicationService.attached.count, 0)
        XCTAssertEqual(applicationService.markedAppliedIds, [])
        // Both cover letter and screening run in parallel; spy returns cover_letter output for both.
        XCTAssertEqual(Set(expertService.runTypes), [.coverLetterArchitect, .screeningAnswerStudio])
        XCTAssertEqual(expertService.appliedRunIds, [])
        XCTAssertEqual(expertService.appliedWorkflowTypes, [])
        XCTAssertEqual(applicationService.savedReports.count, 0)
        XCTAssertNil(vm.package?.application)
        XCTAssertEqual(vm.package?.jobTitle, "iOS Engineer")
        XCTAssertEqual(vm.package?.companyName, "Acme")
        XCTAssertEqual(vm.package?.resumePDFURL, resumeURL)
        XCTAssertEqual(vm.package?.coverLetterText, "Dear Hiring Manager,\nI am excited to apply.")
        XCTAssertEqual(vm.package?.screeningAnswers, [])
        XCTAssertEqual(vm.package?.jobURL?.absoluteString, "https://example.com/job")
    }

    func testRetryAfterAttachmentFailureReusesCreatedApplication() async throws {
        let resumeURL = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(UUID().uuidString).pdf")
        try Data("%PDF package save".utf8).write(to: resumeURL)
        defer { try? FileManager.default.removeItem(at: resumeURL) }

        let resumeProvider = SubmitResumeProviderSpy(pdfURL: resumeURL)
        let applicationService = SubmitApplicationTrackingSpy()
        let expertService = SubmitExpertWorkflowSpy()
        let vm = SubmitApplicationViewModel(
            resumeProvider: resumeProvider,
            applicationService: applicationService,
            expertService: expertService
        )
        vm.jobTitle = "iOS Engineer"
        vm.companyName = "Acme"
        vm.sourceURLString = "https://example.com/job"

        await vm.submit(token: "tok")
        applicationService.failNextAttachment = true
        await vm.savePackageToMe(token: "tok")
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertNil(vm.package?.application)
        XCTAssertTrue(applicationService.savedReports.isEmpty)

        await vm.savePackageToMe(token: "tok")
        XCTAssertNil(vm.errorMessage)
        XCTAssertNotNil(vm.package?.application)
        XCTAssertEqual(applicationService.createdRequests.count, 1)
        XCTAssertEqual(applicationService.attached.count, 2)
        XCTAssertEqual(applicationService.attached.first?.0, applicationService.attached.last?.0)
    }

    func testSubmitApplicationPackageSaveToMePersistsJobLinkAndCoverLetter() async throws {
        let resumeURL = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(UUID().uuidString).pdf")
        try Data("%PDF package save".utf8).write(to: resumeURL)
        defer { try? FileManager.default.removeItem(at: resumeURL) }

        let resumeProvider = SubmitResumeProviderSpy(pdfURL: resumeURL)
        let applicationService = SubmitApplicationTrackingSpy()
        let expertService = SubmitExpertWorkflowSpy()
        let vm = SubmitApplicationViewModel(
            resumeProvider: resumeProvider,
            applicationService: applicationService,
            expertService: expertService
        )
        vm.jobTitle = "iOS Engineer"
        vm.companyName = "Acme"
        vm.sourceURLString = "https://example.com/job"

        await vm.submit(token: "tok")
        await vm.savePackageToMe(token: "tok")

        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(applicationService.createdRequests.count, 1)
        XCTAssertEqual(applicationService.createdRequests.first?.jobExtraction?["job_title"]?.stringValue, "iOS Engineer")
        XCTAssertEqual(applicationService.createdRequests.first?.jobExtraction?["company_name"]?.stringValue, "Acme")
        XCTAssertEqual(applicationService.createdRequests.first?.jobTitle, "iOS Engineer")
        XCTAssertEqual(applicationService.createdRequests.first?.companyName, "Acme")
        XCTAssertEqual(applicationService.createdRequests.first?.sourceURL, "https://example.com/job")
        XCTAssertEqual(applicationService.createdRequests.first?.optimizationId, "opt-1")
        XCTAssertEqual(applicationService.createdRequests.first?.optimizedResumeId, "opt-1")
        XCTAssertEqual(
            applicationService.createdRequests.first?.jobExtraction?["submit_package"]?["job_url"]?.stringValue,
            "https://example.com/job"
        )
        XCTAssertEqual(
            applicationService.createdRequests.first?.jobExtraction?["submit_package"]?["cover_letter_text"]?.stringValue,
            "Dear Hiring Manager,\nI am excited to apply."
        )
        XCTAssertEqual(applicationService.attached.first?.0, "app-1")
        XCTAssertEqual(applicationService.attached.first?.1, "opt-1")
        XCTAssertEqual(applicationService.markedAppliedIds, [])
        XCTAssertEqual(expertService.appliedRunIds, ["run-1"])
        XCTAssertEqual(expertService.appliedWorkflowTypes, [.coverLetterArchitect])
        XCTAssertEqual(applicationService.savedReports.count, 1)
        XCTAssertEqual(applicationService.savedReports.first?.0, "app-1")
        XCTAssertEqual(applicationService.savedReports.first?.1, "run-1")
        XCTAssertEqual(vm.package?.application?.id, "app-1")
        XCTAssertEqual(vm.package?.application?.sourceURL, "https://example.com/job")
    }

    func testSubmitApplicationPackageUsesProviderJobURLWhenFormEmpty() async throws {
        let resumeURL = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(UUID().uuidString).pdf")
        try Data("%PDF provider url".utf8).write(to: resumeURL)
        defer { try? FileManager.default.removeItem(at: resumeURL) }

        let resumeProvider = SubmitResumeProviderSpy(pdfURL: resumeURL)
        let applicationService = SubmitApplicationTrackingSpy()
        let expertService = SubmitExpertWorkflowSpy()
        let vm = SubmitApplicationViewModel(
            resumeProvider: resumeProvider,
            applicationService: applicationService,
            expertService: expertService
        )
        vm.jobTitle = "iOS Engineer"
        vm.companyName = "Acme"

        await vm.submit(token: "tok")

        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(vm.sourceURLString, "https://example.com/job-from-optimization")
        XCTAssertEqual(vm.package?.sourceURLString, "https://example.com/job-from-optimization")
        XCTAssertEqual(vm.package?.jobURL?.absoluteString, "https://example.com/job-from-optimization")
        XCTAssertEqual(vm.package?.coverLetterText, "Dear Hiring Manager,\nI am excited to apply.")
    }

    func testSubmitApplicationPackageSaveToMeUsesProviderJobURLWhenFormEmpty() async throws {
        let resumeURL = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(UUID().uuidString).pdf")
        try Data("%PDF provider save".utf8).write(to: resumeURL)
        defer { try? FileManager.default.removeItem(at: resumeURL) }

        let resumeProvider = SubmitResumeProviderSpy(pdfURL: resumeURL)
        let applicationService = SubmitApplicationTrackingSpy()
        let expertService = SubmitExpertWorkflowSpy()
        let vm = SubmitApplicationViewModel(
            resumeProvider: resumeProvider,
            applicationService: applicationService,
            expertService: expertService
        )
        vm.jobTitle = "iOS Engineer"
        vm.companyName = "Acme"

        await vm.submit(token: "tok")
        await vm.savePackageToMe(token: "tok")

        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(applicationService.createdRequests.first?.sourceURL, "https://example.com/job-from-optimization")
        XCTAssertEqual(applicationService.savedReports.count, 1)
        XCTAssertEqual(vm.package?.application?.sourceURL, "https://example.com/job-from-optimization")
        XCTAssertEqual(vm.package?.coverLetterText, "Dear Hiring Manager,\nI am excited to apply.")
    }

    func testSubmitApplicationPackageUsesFallbackCompanyWhenMissing() async throws {
        let resumeURL = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(UUID().uuidString).pdf")
        try Data("%PDF missing company".utf8).write(to: resumeURL)
        defer { try? FileManager.default.removeItem(at: resumeURL) }

        let resumeProvider = SubmitResumeProviderSpy(pdfURL: resumeURL)
        resumeProvider.company = nil
        let applicationService = SubmitApplicationTrackingSpy()
        let expertService = SubmitExpertWorkflowSpy()
        let vm = SubmitApplicationViewModel(
            resumeProvider: resumeProvider,
            applicationService: applicationService,
            expertService: expertService
        )

        XCTAssertTrue(vm.canSubmit)
        XCTAssertEqual(vm.missingContextMessage, "Company was not detected. You can edit it, or the package will use Company not specified.")

        await vm.submit(token: "tok")
        await vm.savePackageToMe(token: "tok")

        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(applicationService.createdRequests.first?.jobTitle, "Existing Role")
        XCTAssertEqual(applicationService.createdRequests.first?.companyName, "Company not specified")
        XCTAssertEqual(vm.package?.application?.companyName, "Acme")
    }

    func testSubmitApplicationPackageIncludesScreeningAnswersWhenPersistSucceeds() async throws {
        let resumeURL = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(UUID().uuidString).pdf")
        try Data("%PDF screening".utf8).write(to: resumeURL)
        defer { try? FileManager.default.removeItem(at: resumeURL) }

        let resumeProvider = SubmitResumeProviderSpy(pdfURL: resumeURL)
        let applicationService = SubmitApplicationTrackingSpy()
        let expertService = SubmitExpertWorkflowWithScreeningSpy()
        let vm = SubmitApplicationViewModel(
            resumeProvider: resumeProvider,
            applicationService: applicationService,
            expertService: expertService
        )
        vm.jobTitle = "iOS Engineer"
        vm.companyName = "Acme"

        await vm.submit(token: "tok")
        await vm.savePackageToMe(token: "tok")

        XCTAssertNil(vm.errorMessage)
        // Both workflows ran.
        XCTAssertEqual(Set(expertService.runTypes), [.coverLetterArchitect, .screeningAnswerStudio])
        // Both were applied in order.
        XCTAssertEqual(expertService.appliedRunIds, ["run-cl", "run-screening"])
        XCTAssertEqual(expertService.appliedWorkflowTypes, [.coverLetterArchitect, .screeningAnswerStudio])
        // Screening apply used original backend indices; entry at index 1 had empty answer → filtered.
        XCTAssertEqual(expertService.appliedScreeningIndices.first, [0, 2])
        // Both reports persisted.
        XCTAssertEqual(applicationService.savedReports.count, 2)
        // Package carries the two non-empty screening answers.
        XCTAssertEqual(vm.package?.screeningAnswers.count, 2)
        XCTAssertEqual(vm.package?.screeningAnswers.first?.question, "Why this role?")
        XCTAssertEqual(vm.package?.screeningAnswers.last?.question, "Expected salary?")
        XCTAssertEqual(vm.package?.screeningAnswers.last?.confidenceNote, "Market rate")
        XCTAssertEqual(vm.package?.coverLetterText, "Dear Hiring Manager,\nI am excited to apply.")
    }
}

@MainActor
private final class Story6ResumeLibrarySpy: ResumeLibraryServiceProtocol, @unchecked Sendable {
    private var results: [Result<SavedResume, Error>]

    init(results: [Result<SavedResume, Error>]) {
        self.results = results
    }

    func listSavedResumes(token: String) async throws -> [SavedResume] { [] }

    func saveResume(id: String, displayName: String, token: String) async throws -> SavedResume {
        guard !results.isEmpty else { throw URLError(.badServerResponse) }
        return try results.removeFirst().get()
    }

    func deleteResume(id: String, token: String) async throws {}

    func renameResume(id: String, displayName: String, token: String) async throws -> SavedResume {
        throw URLError(.unsupportedURL)
    }

    func downloadResumePDF(id: String, token: String) async throws -> URL {
        throw URLError(.unsupportedURL)
    }
}

@MainActor
private final class ManualEditOptimizationSpy: ResumeOptimizationServiceProtocol, @unchecked Sendable {
    var appliedRequests: [RefineSectionApplyRequest] = []
    private let applyResult: Bool
    private let error: Error?

    init(applyResult: Bool = true, error: Error? = nil) {
        self.applyResult = applyResult
        self.error = error
    }

    func optimize(resumeId: String, jobDescriptionId: String, token: String) async throws -> OptimizeResponse {
        OptimizeResponse(success: true, sections: [], optimizationId: "opt-1", error: nil)
    }

    func refineSection(_ request: RefineSectionRequest, token: String) async throws -> RefineSectionResponse {
        RefineSectionResponse(success: true, original: nil, suggested: nil, error: nil)
    }

    func applySectionRefine(_ request: RefineSectionApplyRequest, token: String) async throws -> Bool {
        if let error { throw error }
        appliedRequests.append(request)
        return applyResult
    }
}

@MainActor
private final class ManualEditAnalysisSpy: ResumeAnalysisServiceProtocol, @unchecked Sendable {
    var rescannedOptimizationIds: [String] = []
    private let rescanResponse: ATSRescanResponse

    init(rescanResponse: ATSRescanResponse? = nil) {
        let fallback = ATSRescanResponse(success: true, optimizedScore: 86, originalScore: 71)
        self.rescanResponse = rescanResponse ?? fallback
    }

    func score(resumeId: String, jobDescription: String, token: String) async throws -> ResumeAnalysis {
        ResumeAnalysis(overall: 0, ats: 0, content: 0, design: 0, missingKeywords: [])
    }

    func improvements(resumeId: String, jobDescription: String, token: String) async throws -> [ResumeImprovement] {
        []
    }

    func rescan(optimizationId: String, token: String) async throws -> ATSRescanResponse {
        rescannedOptimizationIds.append(optimizationId)
        return rescanResponse
    }
}

@MainActor
private final class SubmitResumeProviderSpy: SubmitResumePDFProviding {
    let optimizationIdentifier: String? = "opt-1"
    var jobTitle: String? = "Existing Role"
    var company: String? = "Existing Co"
    var contact: ResumeContact? = nil
    var jobURLString: String? = nil
    var downloadCalls = 0
    private let pdfURL: URL

    init(pdfURL: URL) {
        self.pdfURL = pdfURL
    }

    func downloadPDF(token: String?) async throws -> URL {
        downloadCalls += 1
        return pdfURL
    }

    func refreshSubmitPackageContext(token: String?) async {
        if jobURLString == nil {
            jobURLString = "https://example.com/job-from-optimization"
        }
    }
}

@MainActor
private final class SubmitApplicationTrackingSpy: ApplicationTrackingServiceProtocol, @unchecked Sendable {
    var createdRequests: [ApplicationCreateRequest] = []
    var failNextAttachment = false
    var attached: [(String, String)] = []
    var markedAppliedIds: [String] = []
    var savedReports: [(String, String)] = []

    func listApplications(token: String?) async throws -> [ApplicationItem] { [] }

    func fetchDetail(id: String, token: String?) async throws -> ApplicationDetailEnvelope {
        ApplicationDetailEnvelope(success: true, application: createdApplication, htmlUrl: nil, jsonUrl: nil)
    }

    func createApplication(_ request: ApplicationCreateRequest, token: String?) async throws -> ApplicationItem {
        createdRequests.append(request)
        return createdApplication
    }

    func markApplied(id: String, token: String?) async throws {
        markedAppliedIds.append(id)
    }

    func attachOptimized(applicationId: String, optimizedResumeId: String, token: String?) async throws {
        attached.append((applicationId, optimizedResumeId))
        if failNextAttachment {
            failNextAttachment = false
            throw APIClientError.serverError(status: 500, message: "Attachment failed")
        }
    }

    func fetchExpertReports(applicationId: String, token: String?) async throws -> [ApplicationExpertReportItem] { [] }

    func saveExpertReport(applicationId: String, runId: String, token: String?) async throws -> ApplicationExpertReportItem {
        savedReports.append((applicationId, runId))
        return ApplicationExpertReportItem(
            id: "report-1",
            reportTitle: "Cover Letter",
            workflowType: ExpertWorkflowType.coverLetterArchitect.rawValue,
            savedAt: nil
        )
    }

    private var createdApplication: ApplicationItem {
        ApplicationItem(
            id: "app-1",
            jobTitle: "iOS Engineer",
            companyName: "Acme",
            status: "saved",
            optimizationId: "opt-1"
        )
    }
}

@MainActor
private final class SubmitExpertWorkflowSpy: ExpertWorkflowServiceProtocol, @unchecked Sendable {
    var runTypes: [ExpertWorkflowType] = []
    var appliedRunIds: [String] = []
    var appliedWorkflowTypes: [ExpertWorkflowType] = []

    func run(type: ExpertWorkflowType, optimizationId: String, token: String?, evidenceInputs: [String: JSONValue]) async throws -> ExpertWorkflowRunCreateResponseDTO {
        runTypes.append(type)
        let output: String
        if type == .atsOptimizationReport {
            output = #""ats_report":{"recommended_keywords_to_add":["SwiftUI","CI/CD"],"keyword_placements":[{"keyword":"SwiftUI","section":"skills"}]}"#
        } else {
            output = #""cover_letter_variants":[{"tone":"Concise","letter":"Dear Hiring Manager,\nI am excited to apply."}]"#
        }
        let json = """
        {
          "workflow_type": "\(type.rawValue)",
          "run_id": "run-1",
          "status": "completed",
          "output": {
            \(output)
          }
        }
        """
        return try JSONDecoder().decode(ExpertWorkflowRunCreateResponseDTO.self, from: Data(json.utf8))
    }

    func getStatus(runId: String, token: String?) async throws -> ExpertWorkflowRunSnapshot {
        ExpertWorkflowRunSnapshot(runId: runId, status: "completed", workflowTypeRaw: ExpertWorkflowType.coverLetterArchitect.rawValue, output: .object([:]), missingEvidence: [])
    }

    func apply(runId: String, workflowType: ExpertWorkflowType, token: String?, selectionIndex: Int?, screeningSelectedIndices: [Int]?, selectedFields: [String]?, acceptScoreDecrease: Bool) async throws -> ExpertWorkflowApplyResponseDTO {
        appliedRunIds.append(runId)
        appliedWorkflowTypes.append(workflowType)
        let json = """
        {
          "success": true,
          "workflow_type": "\(workflowType.rawValue)",
          "updated_fields": [],
          "apply_mode": "default",
          "selection_index": 0
        }
        """
        return try JSONDecoder().decode(ExpertWorkflowApplyResponseDTO.self, from: Data(json.utf8))
    }
}

/// Spy that returns real screening answers for .screeningAnswerStudio
/// (index 1 has an empty answer and will be filtered out; surviving IDs are [0, 2]).
@MainActor
private final class SubmitExpertWorkflowWithScreeningSpy: ExpertWorkflowServiceProtocol, @unchecked Sendable {
    var runTypes: [ExpertWorkflowType] = []
    var appliedRunIds: [String] = []
    var appliedWorkflowTypes: [ExpertWorkflowType] = []
    var appliedScreeningIndices: [[Int]] = []

    func run(type: ExpertWorkflowType, optimizationId: String, token: String?, evidenceInputs: [String: JSONValue]) async throws -> ExpertWorkflowRunCreateResponseDTO {
        runTypes.append(type)
        let runId: String
        let output: String
        switch type {
        case .screeningAnswerStudio:
            runId = "run-screening"
            output = """
            "screening_answers":[
              {"question":"Why this role?","answer":"Aligns with my goals.","evidence_used":[]},
              {"question":"Gap?","answer":"","evidence_used":[]},
              {"question":"Expected salary?","answer":"70k","evidence_used":[],"confidence_note":"Market rate"}
            ]
            """
        default:
            runId = "run-cl"
            output = #""cover_letter_variants":[{"tone":"Concise","letter":"Dear Hiring Manager,\nI am excited to apply."}]"#
        }
        let json = """
        {"workflow_type":"\(type.rawValue)","run_id":"\(runId)","status":"completed","output":{\(output)}}
        """
        return try JSONDecoder().decode(ExpertWorkflowRunCreateResponseDTO.self, from: Data(json.utf8))
    }

    func getStatus(runId: String, token: String?) async throws -> ExpertWorkflowRunSnapshot {
        ExpertWorkflowRunSnapshot(runId: runId, status: "completed", workflowTypeRaw: ExpertWorkflowType.coverLetterArchitect.rawValue, output: .object([:]), missingEvidence: [])
    }

    func apply(runId: String, workflowType: ExpertWorkflowType, token: String?, selectionIndex: Int?, screeningSelectedIndices: [Int]?, selectedFields: [String]?, acceptScoreDecrease: Bool) async throws -> ExpertWorkflowApplyResponseDTO {
        appliedRunIds.append(runId)
        appliedWorkflowTypes.append(workflowType)
        if let idx = screeningSelectedIndices { appliedScreeningIndices.append(idx) }
        let json = """
        {"success":true,"workflow_type":"\(workflowType.rawValue)","updated_fields":[],"apply_mode":"default","selection_index":0}
        """
        return try JSONDecoder().decode(ExpertWorkflowApplyResponseDTO.self, from: Data(json.utf8))
    }
}
