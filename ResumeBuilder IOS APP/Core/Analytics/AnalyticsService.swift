import Foundation

protocol AnalyticsTransport: Sendable {
    func capture(event: String, properties: [String: String], distinctId: String) async throws
    func alias(previousDistinctId: String, userDistinctId: String, properties: [String: String]) async throws
    func identify(distinctId: String, userProperties: [String: String]) async throws
}

struct PostHogAnalyticsTransport: AnalyticsTransport, Sendable {
    private let apiKey: String
    private let host: URL
    private let session: URLSession

    init(apiKey: String, host: URL, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.host = host
        self.session = session
    }

    func capture(event: String, properties: [String: String], distinctId: String) async throws {
        try await post(
            event: event,
            distinctId: distinctId,
            properties: Self.withPersonScope(properties)
        )
    }

    /// Adds the person-scoped `$set` block to an event's properties.
    ///
    /// WP-63 story 5. This is on the **production** send path deliberately.
    /// `AnalyticsService.buildCapturePayload` looked like the payload builder and
    /// is asserted by the tests, but nothing in the app calls it — `track(_:)`
    /// composes its own dictionary and hands it to this transport. A fix applied
    /// only to that builder would have passed its tests and shipped nothing.
    nonisolated static func withPersonScope(_ properties: [String: String]) -> [String: Any] {
        var out = properties.mapValues { $0 as Any }
        // Derive the person value from THIS payload's event property rather than
        // re-reading UserDefaults. `track(_:)` snapshots the event property and
        // then hands off to an async Task, so a sign-in or reset landing in
        // between would otherwise make `$set.is_internal_tester` disagree with
        // the event's own `is_internal_tester` on the same payload — the exact
        // disagreement this whole change exists to remove. Deriving from the
        // snapshot makes them agree by construction, not by timing.
        //
        // The fallback covers direct transport callers that never went through
        // `track(_:)` and so carry no event property.
        let personValue = properties["is_internal_tester"]
            ?? AnalyticsService.personScopedProperties["is_internal_tester"]
            ?? "false"
        out["$set"] = ["is_internal_tester": personValue]
        return out
    }

    func alias(previousDistinctId: String, userDistinctId: String, properties: [String: String]) async throws {
        try await post(
            event: "$create_alias",
            distinctId: previousDistinctId,
            properties: properties
                .merging(["alias": userDistinctId]) { current, _ in current }
                .mapValues { $0 as Any }
        )
    }

    func identify(distinctId: String, userProperties: [String: String]) async throws {
        try await post(
            event: "$identify",
            distinctId: distinctId,
            properties: ["$set": userProperties as Any]
        )
    }

    private func post(event: String, distinctId: String, properties: [String: Any]) async throws {
        var request = URLRequest(url: host.appendingPathComponent("capture"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "api_key": apiKey,
            "event": event,
            "distinct_id": distinctId,
            "properties": properties,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw AnalyticsError.transportFailed
        }
    }
}

enum AnalyticsError: Error, Equatable {
    case transportFailed
    case disabled
}

enum AnalyticsFlowVersion: String, Sendable {
    case fitGateV1 = "fit_gate_v1"
    case directOptimizeV2 = "direct_optimize_v2"

    static func current(isFitCheckEnabled: Bool) -> Self {
        isFitCheckEnabled ? .fitGateV1 : .directOptimizeV2
    }
}

/// Which of the two optimize paths produced an `optimization_completed`.
///
/// They are not the same event in product terms and must never be pooled again:
/// `.direct` ends on the résumé with nothing to accept, `.applied` ends a review
/// the user explicitly accepted. Splitting them is what makes
/// "completed → viewed the result" answerable.
enum OptimizationCompletionPath: String, Sendable {
    /// The optimize call returned an `optimizationId` outright, no review step.
    case direct
    /// The user accepted a reviewed set of changes.
    case applied
    /// Re-derived from the server after a timeout or an already-applied review,
    /// rather than observed live. Counted separately so recovery replays cannot
    /// masquerade as fresh completions.
    case recovered
}

enum AnalyticsEvent: Sendable {
    case appLaunched(isAuthenticated: Bool)
    case guestModeStarted
    /// A Supabase anonymous session was created for a guest. Fires alongside
    /// `guest_mode_started`, not instead of it, so the guest baseline stays
    /// comparable across the rollout.
    case anonymousSessionStarted
    case resumeUploaded(fileType: String)
    case jobAdded(hasURL: Bool, hasPaste: Bool)
    case analysisCTATapped(source: String, flowVersion: AnalyticsFlowVersion, hasURL: Bool, hasPaste: Bool)
    /// `wordCountBucket`: how much job text was pasted ("0", "1-24", "25-49", "50-99", "100+"),
    /// never the text itself.
    case jobInputValidationShown(surface: String, reason: String, wordCountBucket: String? = nil)
    /// `hasURL`/`hasPaste` become `job_source`. A scraped URL and a pasted
    /// description are different inputs with different failure modes, so a
    /// score that differs between them is otherwise unattributable.
    case freeATSCompleted(scoreBucket: String, hasURL: Bool, hasPaste: Bool)
    /// The score screen's "Sign in to Optimize" wall (WP-48 S2).
    ///
    /// A session-less guest is shown their match score and then told to sign in
    /// before anything else happens. Until this event there was no way to tell a
    /// guest who saw that wall and turned around from one who never got a score
    /// at all — the two are the same absence in the funnel.
    ///
    /// `score_bucket` is the bucket the wall was shown alongside, so acceptance
    /// can be read against what the user had just been told about their résumé.
    case scoreScreenSignInTapped(source: String, scoreBucket: String)
    case signInCompleted
    case accountDeleted
    case optimizationStarted(resumeId: String?, jobDescriptionId: String?, hasURL: Bool, hasPaste: Bool)
    /// A check finished and its result is about to show. `durationMs` runs from the
    /// start of the check, upload included, and never includes reading time, which
    /// `optimization_started` to `optimization_completed` does. With `result`
    /// `apply_review` there is no result screen yet: the wait goes on through the apply.
    case checkResultReady(durationMs: Int, result: String)
    /// One event name, two different moments — which is why the funnel built on
    /// it was unreadable.
    ///
    /// `.direct` is the optimize call returning an `optimizationId` outright, with
    /// no review to accept. `.applied` is the user accepting a reviewed set of
    /// changes. Over 30 days these were 267 and 23 of 290 respectively, mixed
    /// into one event, so "completed → viewed the result" measured a population
    /// that was mostly on a path with no result screen at the end of it.
    /// The backend emits this name too; `emitter` separates that as well.
    case optimizationCompleted(optimizationId: String?, reviewId: String?, path: OptimizationCompletionPath)
    case optimizationStateRecovered(optimizationId: String)
    case optimizationStateRecoveryFailed(reason: String, errorCode: String)
    case optimizationApplyStarted(reviewId: String, approvedGroupCount: Int)
    case optimizationApplySucceeded(optimizationId: String, reviewId: String)
    case optimizationApplyFailed(reviewId: String, reason: String, errorCode: String)
    case optimizedViewed(optimizationId: String)
    case optimizedPreviewRendered(optimizationId: String)
    case savedResumePromptViewed(optimizationId: String)
    case saveStarted(optimizationId: String)
    case saveSuccess(optimizationId: String)
    case saveFailed(optimizationId: String, reason: String, errorCode: String)
    case exportStarted(optimizationId: String)
    /// `hasCoverLetter` / `hasScreeningAnswers` describe what the share sheet actually
    /// carried, not what exists. Without them there is no way to tell whether anyone
    /// ever exports a full application package.
    case exportSuccess(optimizationId: String, hasCoverLetter: Bool = false, hasScreeningAnswers: Bool = false, pdfPath: String? = nil)
    case appStoreReviewRequested(source: String)
    case exportShareResult(optimizationId: String, outcome: String)
    case exportFailed(optimizationId: String, errorCode: String)
    case diagnosisViewed(matchScore: Int)
    case recommendationViewed(surface: String, safetyState: String, reviewId: String?, itemId: String?)
    case recommendationIncluded(surface: String, safetyState: String, evidenceState: String, reviewId: String?, itemId: String?)
    case recommendationEdited(surface: String, safetyState: String, reviewId: String?, itemId: String?)
    case recommendationSkipped(surface: String, safetyState: String, evidenceState: String, reviewId: String?, itemId: String?)
    case recommendationBlocked(surface: String, reason: String, reviewId: String?, itemId: String?)
    /// Counts only — quote content never leaves the device.
    case recommendationEvidenceShown(surface: String, jobQuoteCount: Int, resumeQuoteCount: Int, reviewId: String?, itemId: String?)
    case atsImproveTapped(currentScore: Int)
    /// A rescan measured lower than the user had already been shown. The
    /// display holds at the higher number; this counts how often that happens.
    case improveScoreRegressed(previous: Int, measured: Int)
    case exportPdfTapped(optimizationId: String)
    case exportCTASeen(optimizationId: String)
    /// The "See what changed" link on the Optimized screen. Measures whether
    /// demoting diagnosis from a checkpoint to a link lost anything.
    case whatChangedTapped(optimizationId: String)
    case submitPackageSaved(hasCoverLetter: Bool)
    // Fit-First Triage (WP-12)
    case fitCheckStarted
    case fitCheckCompleted(verdict: String, matchScore: Int)
    case fitCheckOptimizeTapped
    case fitCheckSkipped
    // Upload / import journey (WP-18)
    case resumeUploadCTATapped(source: String)
    /// `fileType`/`sizeBucket` describe the résumé the user is **already
    /// holding** when the picker opens, or `"none"` when their hands are empty.
    ///
    /// Opened-then-cancelled means two different things depending on that:
    /// nothing-to-nothing is a real drop-off at the upload step, while an
    /// abandoned replacement is a user who still has a résumé and has lost
    /// nothing. Pooled, they made the picker's cancel rate unreadable. The keys
    /// match `resume_file_selected` so the whole step joins on one set of
    /// columns.
    case resumeFilePickerOpened(source: String, fileType: String, sizeBucket: String)
    case resumeFilePickerCancelled(source: String, fileType: String, sizeBucket: String)
    /// `source` keeps the selection joinable to the CTA and picker impression
    /// that led to it without sending a filename or any résumé content.
    case resumeFileSelected(source: String, fileType: String, sizeBucket: String)
    case resumeUploadPreflightRejected(reason: String)
    case resumeUploadStarted(fileType: String)
    case resumeUploadFailed(failureStage: String, errorCode: String)
    case resumeUploadSucceeded(fileType: String)
    case resumeUploadErrorShown(errorCode: String)
    case resumeUploadSheetDismissed(source: String)
    case resumeUploadComingSoonTapped(route: String)
    case resumeUploadCTASeen(source: String)
    case secondJobStarted
    /// The one-time "your résumé goes to OpenAI" question before the first check
    /// (App Review 5.1.2(i)). `declined` covers "Not now" and swiping it away.
    case aiConsentShown(source: String)
    case aiConsentAccepted(source: String)
    case aiConsentDeclined(source: String)
    /// Export credits paywall (StoreKit spec 10.3). Shown only after the server
    /// answers 402 `export_credits_required`. Prices come from StoreKit, never typed.
    case paywallShown(optimizationId: String, balance: Int)
    case paywallDismissed(optimizationId: String, balance: Int)
    case purchaseStarted(productId: String)
    case purchaseCancelled(productId: String)
    case purchasePending(productId: String)
    /// Fired only after the server granted the credits, not when StoreKit returned.
    case purchaseCompleted(productId: String, price: String, currency: String, creditsGranted: Int)
    case purchaseFailed(productId: String, reason: String)
    // Pricing v2 funnel (plan section 6). The older names above keep firing
    // through 1.6.0 so current dashboards do not break.
    /// First Home appearance per install. `entry`: `home` or `shared_job`.
    case onboardingStarted(entry: String)
    /// A résumé reached the server, or the sample was opened. `method`: `file` or `sample`.
    case cvUploaded(method: String)
    /// A Match Score on screen. `source`: `own` or `sample`.
    case matchScoreViewed(source: String, scoreBucket: String)
    case pdfPreviewViewed(optimizationId: String, template: String)
    /// The export paywall appeared. `entryPoint`: `optimized` or `preview`.
    case paywallViewed(entryPoint: String, balance: Int)
    /// A file reached the share sheet. `source`: `grant`, `pack`, `subscription` or `ungated`.
    case exportCompleted(optimizationId: String, source: String)
    /// The job input card appeared after a CV was picked. `mode`: `link` or `description`.
    /// Without it, a user who picked a CV and left cannot be told apart from one
    /// who never reached the job step (founder baseline, 2026-11-21).
    case jobInputSeen(source: String, mode: String)
    /// The user chose a different row on the export paywall.
    case paywallOfferSelected(productId: String, isSubscription: Bool)

    nonisolated var name: String {
        switch self {
        case .appLaunched: return "app_launched"
        case .guestModeStarted: return "guest_mode_started"
        case .anonymousSessionStarted: return "anonymous_session_started"
        case .resumeUploaded: return "resume_uploaded"
        case .jobAdded: return "job_added"
        case .analysisCTATapped: return "analysis_cta_tapped"
        case .jobInputValidationShown: return "job_input_validation_shown"
        case .freeATSCompleted: return "free_ats_completed"
        case .scoreScreenSignInTapped: return "score_screen_signin_tapped"
        case .signInCompleted: return "sign_in_completed"
        case .accountDeleted: return "account_deleted"
        case .optimizationStarted: return "optimization_started"
        case .checkResultReady: return "check_result_ready"
        case .optimizationCompleted: return "optimization_completed"
        case .optimizationStateRecovered: return "optimization_state_recovered"
        case .optimizationStateRecoveryFailed: return "optimization_state_recovery_failed"
        case .optimizationApplyStarted: return "optimization_apply_started"
        case .optimizationApplySucceeded: return "optimization_apply_succeeded"
        case .optimizationApplyFailed: return "optimization_apply_failed"
        case .optimizedViewed: return "optimized_viewed"
        case .optimizedPreviewRendered: return "optimized_preview_rendered"
        case .savedResumePromptViewed: return "saved_resume_prompt_viewed"
        case .saveStarted: return "save_started"
        case .saveSuccess: return "save_success"
        case .saveFailed: return "save_failed"
        case .exportStarted: return "export_started"
        case .exportSuccess: return "export_success"
        case .appStoreReviewRequested: return "app_store_review_requested"
        case .exportShareResult: return "export_share_result"
        case .exportFailed: return "export_failed"
        case .diagnosisViewed: return "diagnosis_viewed"
        case .recommendationViewed: return "recommendation_viewed"
        case .recommendationIncluded: return "recommendation_included"
        case .recommendationEdited: return "recommendation_edited"
        case .recommendationSkipped: return "recommendation_skipped"
        case .recommendationBlocked: return "recommendation_blocked"
        case .recommendationEvidenceShown: return "recommendation_evidence_shown"
        case .atsImproveTapped: return "ats_improve_tapped"
        case .improveScoreRegressed: return "improve_score_regressed"
        case .exportPdfTapped: return "export_pdf_tapped"
        case .exportCTASeen: return "export_cta_seen"
        case .whatChangedTapped: return "what_changed_tapped"
        case .submitPackageSaved: return "submit_package_saved"
        case .fitCheckStarted: return "fit_check_started"
        case .fitCheckCompleted: return "fit_check_completed"
        case .fitCheckOptimizeTapped: return "fit_check_optimize_tapped"
        case .fitCheckSkipped: return "fit_check_skipped"
        case .resumeUploadCTATapped: return "resume_upload_cta_tapped"
        case .resumeFilePickerOpened: return "resume_file_picker_opened"
        case .resumeFilePickerCancelled: return "resume_file_picker_cancelled"
        case .resumeFileSelected: return "resume_file_selected"
        case .resumeUploadPreflightRejected: return "resume_upload_preflight_rejected"
        case .resumeUploadStarted: return "resume_upload_started"
        case .resumeUploadFailed: return "resume_upload_failed"
        case .resumeUploadSucceeded: return "resume_upload_succeeded"
        case .resumeUploadErrorShown: return "resume_upload_error_shown"
        case .resumeUploadSheetDismissed: return "resume_upload_sheet_dismissed"
        case .resumeUploadComingSoonTapped: return "resume_upload_coming_soon_tapped"
        case .resumeUploadCTASeen: return "resume_upload_cta_seen"
        case .secondJobStarted: return "second_job_started"
        case .aiConsentShown: return "ai_consent_shown"
        case .aiConsentAccepted: return "ai_consent_accepted"
        case .aiConsentDeclined: return "ai_consent_declined"
        case .paywallShown: return "paywall_shown"
        case .paywallDismissed: return "paywall_dismissed"
        case .purchaseStarted: return "purchase_started"
        case .purchaseCancelled: return "purchase_cancelled"
        case .purchasePending: return "purchase_pending"
        case .purchaseCompleted: return "purchase_completed"
        case .purchaseFailed: return "purchase_failed"
        case .onboardingStarted: return "onboarding_started"
        case .cvUploaded: return "cv_uploaded"
        case .matchScoreViewed: return "match_score_viewed"
        case .pdfPreviewViewed: return "pdf_preview_viewed"
        case .paywallViewed: return "paywall_viewed"
        case .jobInputSeen: return "job_input_seen"
        case .paywallOfferSelected: return "paywall_offer_selected"
        case .exportCompleted: return "export_completed"
        }
    }

    nonisolated var properties: [String: String] {
        switch self {
        case .appLaunched(let isAuthenticated):
            return ["is_authenticated": isAuthenticated ? "true" : "false"]
        case .guestModeStarted, .anonymousSessionStarted, .signInCompleted, .accountDeleted,
             .fitCheckOptimizeTapped, .fitCheckSkipped, .secondJobStarted:
            return [:]
        case .optimizationStarted(let resumeId, let jobDescriptionId, let hasURL, let hasPaste):
            return Self.compactProperties([
                "resume_id": resumeId,
                "job_description_id": jobDescriptionId,
                "job_source": Self.jobInputSource(hasURL: hasURL, hasPaste: hasPaste),
            ])
        case .checkResultReady(let durationMs, let result):
            return ["duration_ms": "\(durationMs)", "result": result]
        case .optimizationCompleted(let optimizationId, let reviewId, let path):
            return Self.compactProperties([
                "optimization_id": optimizationId,
                "review_id": reviewId,
                "path": path.rawValue,
                "emitter": "client",
            ])
        case .optimizationStateRecovered(let optimizationId):
            return ["optimization_id": optimizationId]
        case .optimizationStateRecoveryFailed(let reason, let errorCode):
            return ["reason": reason, "error_code": errorCode]
        case .optimizationApplyStarted(let reviewId, let approvedGroupCount):
            return ["review_id": reviewId, "approved_group_count": "\(approvedGroupCount)"]
        case .optimizationApplySucceeded(let optimizationId, let reviewId):
            return ["optimization_id": optimizationId, "review_id": reviewId]
        case .optimizationApplyFailed(let reviewId, let reason, let errorCode):
            return ["review_id": reviewId, "reason": reason, "error_code": errorCode]
        case .optimizedViewed(let optimizationId),
             .optimizedPreviewRendered(let optimizationId),
             .savedResumePromptViewed(let optimizationId),
             .saveStarted(let optimizationId),
             .saveSuccess(let optimizationId),
             .exportStarted(let optimizationId),
             .exportPdfTapped(let optimizationId),
             .exportCTASeen(let optimizationId),
             .whatChangedTapped(let optimizationId):
            return ["optimization_id": optimizationId]
        case .resumeUploaded(let fileType):
            return ["file_type": fileType]
        case .jobAdded(let hasURL, let hasPaste):
            return [
                "has_url": hasURL ? "true" : "false",
                "has_paste": hasPaste ? "true" : "false",
            ]
        case .analysisCTATapped(let source, let flowVersion, let hasURL, let hasPaste):
            return [
                "source": source,
                "flow_version": flowVersion.rawValue,
                "job_input_source": Self.jobInputSource(hasURL: hasURL, hasPaste: hasPaste),
                "extraction_quality": "unknown",
                "requirement_count_bucket": "unknown",
                "score_version": "ats_v2_legacy",
            ]
        case .jobInputValidationShown(let surface, let reason, let wordCountBucket):
            var properties = ["surface": surface, "reason": reason]
            if let wordCountBucket { properties["word_count_bucket"] = wordCountBucket }
            return properties
        case .freeATSCompleted(let scoreBucket, let hasURL, let hasPaste):
            return [
                "score_bucket": scoreBucket,
                "job_source": Self.jobInputSource(hasURL: hasURL, hasPaste: hasPaste),
            ]
        case .scoreScreenSignInTapped(let source, let scoreBucket):
            return ["source": source, "score_bucket": scoreBucket]
        case .exportSuccess(let optimizationId, let hasCoverLetter, let hasScreeningAnswers, let pdfPath):
            var properties = [
                "optimization_id": optimizationId,
                "has_cover_letter": hasCoverLetter ? "true" : "false",
                "has_screening_answers": hasScreeningAnswers ? "true" : "false",
            ]
            if let pdfPath { properties["pdf_path"] = pdfPath }
            return properties
        case .exportShareResult(let optimizationId, let outcome):
            return ["optimization_id": optimizationId, "outcome": outcome]
        case .exportFailed(let optimizationId, let errorCode):
            return ["optimization_id": optimizationId, "error_code": errorCode]
        case .paywallShown(let optimizationId, let balance),
             .paywallDismissed(let optimizationId, let balance):
            return ["optimization_id": optimizationId, "balance": "\(balance)"]
        case .purchaseStarted(let productId),
             .purchaseCancelled(let productId),
             .purchasePending(let productId):
            return ["product_id": productId]
        case .purchaseCompleted(let productId, let price, let currency, let creditsGranted):
            return [
                "product_id": productId,
                "price": price,
                "currency": currency,
                "credits_granted": "\(creditsGranted)",
            ]
        case .purchaseFailed(let productId, let reason):
            return ["product_id": productId, "reason": reason]
        case .onboardingStarted(let entry):
            return ["entry": entry]
        case .cvUploaded(let method):
            return ["method": method]
        case .matchScoreViewed(let source, let scoreBucket):
            return ["source": source, "score_bucket": scoreBucket]
        case .pdfPreviewViewed(let optimizationId, let template):
            return ["optimization_id": optimizationId, "template": template]
        case .paywallViewed(let entryPoint, let balance):
            return ["entry_point": entryPoint, "balance": "\(balance)"]
        case .exportCompleted(let optimizationId, let source):
            return ["optimization_id": optimizationId, "source": source]
        case .jobInputSeen(let source, let mode):
            return ["source": source, "mode": mode]
        case .paywallOfferSelected(let productId, let isSubscription):
            return ["product_id": productId, "is_subscription": isSubscription ? "true" : "false"]
        case .appStoreReviewRequested(let source):
            return ["source": source]
        case .saveFailed(let optimizationId, let reason, let errorCode):
            return ["optimization_id": optimizationId, "reason": reason, "error_code": errorCode]
        case .diagnosisViewed(let matchScore):
            return ["match_score": "\(matchScore)"]
        case .recommendationViewed(let surface, let safetyState, let reviewId, let itemId),
             .recommendationEdited(let surface, let safetyState, let reviewId, let itemId):
            return Self.compactProperties([
                "surface": surface,
                "safety_state": safetyState,
                "review_id": reviewId,
                "item_id": itemId,
            ])
        case .recommendationIncluded(let surface, let safetyState, let evidenceState, let reviewId, let itemId),
             .recommendationSkipped(let surface, let safetyState, let evidenceState, let reviewId, let itemId):
            return Self.compactProperties([
                "surface": surface,
                "safety_state": safetyState,
                "evidence_state": evidenceState,
                "review_id": reviewId,
                "item_id": itemId,
            ])
        case .recommendationBlocked(let surface, let reason, let reviewId, let itemId):
            return Self.compactProperties([
                "surface": surface,
                "reason": reason,
                "review_id": reviewId,
                "item_id": itemId,
            ])
        case .recommendationEvidenceShown(let surface, let jobQuoteCount, let resumeQuoteCount, let reviewId, let itemId):
            return Self.compactProperties([
                "surface": surface,
                "job_quote_count": "\(jobQuoteCount)",
                "resume_quote_count": "\(resumeQuoteCount)",
                "review_id": reviewId,
                "item_id": itemId,
            ])
        case .atsImproveTapped(let currentScore):
            return ["current_score": "\(currentScore)"]
        case .improveScoreRegressed(let previous, let measured):
            // Bucketed, like the backend's optimization_no_lift: this exists to
            // count how often the pipeline goes backwards, not to reconstruct
            // anybody's resume quality from analytics.
            //
            // Bucketed on the drop itself. Expressed as `measured < previous - 10`
            // an exact 10-point fall landed in 5_to_9, under-counting the worst
            // bucket at its own boundary.
            let drop = previous - measured
            return [
                "drop_bucket": drop >= 10 ? "10_plus" : drop >= 5 ? "5_to_9" : "1_to_4",
            ]
        case .submitPackageSaved(let hasCoverLetter):
            return ["has_cover_letter": hasCoverLetter ? "true" : "false"]
        case .fitCheckStarted:
            return [
                "flow_version": AnalyticsFlowVersion.fitGateV1.rawValue,
                "score_version": "ats_v2_legacy",
            ]
        case .fitCheckCompleted(let verdict, let matchScore):
            return [
                "verdict": verdict,
                "match_score": "\(matchScore)",
                "score_bucket": Self.scoreBucket(for: matchScore),
                "flow_version": AnalyticsFlowVersion.fitGateV1.rawValue,
                "score_version": "ats_v2_legacy",
            ]
        case .resumeUploadCTATapped(let source),
             .resumeUploadCTASeen(let source):
            return ["source": source]
        case .resumeFilePickerOpened(let source, let fileType, let sizeBucket),
             .resumeFilePickerCancelled(let source, let fileType, let sizeBucket),
             .resumeFileSelected(let source, let fileType, let sizeBucket):
            return ["source": source, "file_type": fileType, "file_size_bucket": sizeBucket]
        case .resumeUploadPreflightRejected(let reason):
            return ["reason": reason]
        case .resumeUploadStarted(let fileType), .resumeUploadSucceeded(let fileType):
            return ["file_type": fileType]
        case .resumeUploadFailed(let failureStage, let errorCode):
            return ["failure_stage": failureStage, "error_code": errorCode]
        case .resumeUploadErrorShown(let errorCode):
            return ["error_code": errorCode]
        case .resumeUploadSheetDismissed(let source):
            return ["source": source]
        case .resumeUploadComingSoonTapped(let route):
            return ["route": route]
        case .aiConsentShown(let source), .aiConsentAccepted(let source), .aiConsentDeclined(let source):
            return ["source": source]
        }
    }

    nonisolated static func scoreBucket(for score: Int) -> String {
        switch score {
        case ...40: return "0-40"
        case 41...60: return "41-60"
        case 61...80: return "61-80"
        default: return "81-100"
        }
    }

    nonisolated private static func jobInputSource(hasURL: Bool, hasPaste: Bool) -> String {
        switch (hasURL, hasPaste) {
        case (true, true): return "url_and_paste"
        case (true, false): return "url"
        case (false, true): return "paste"
        case (false, false): return "none"
        }
    }

    nonisolated private static func compactProperties(_ values: [String: String?]) -> [String: String] {
        values.compactMapValues { value in
            guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else { return nil }
            return value
        }
    }
}

@MainActor
final class AnalyticsService {
    static let shared = AnalyticsService()

    private let transport: (any AnalyticsTransport)?
    private let distinctIdProvider: () -> String
    nonisolated static let distinctIdKey = "analytics_distinct_id"
    nonisolated static let anonymousSessionIdKey = "analytics_anonymous_session_id"
    nonisolated static let authenticatedUserIdKey = "analytics_authenticated_user_id"
    nonisolated static let internalTesterKey = "analytics_is_internal_tester"

    init(
        transport: (any AnalyticsTransport)? = nil,
        distinctIdProvider: (() -> String)? = nil
    ) {
        if let transport {
            self.transport = transport
        } else if Self.isRunningTests {
            // A test run must never reach the production project. Without this
            // guard every `xcodebuild test` invocation registered as a new person
            // and walked most of the funnel in under a second: three runs on
            // 2026-08-12 produced three "users" of 61, 61 and 57 events each,
            // including `optimization_completed` and `optimization_apply_*`.
            //
            // That traffic is indistinguishable from real users in aggregate and
            // it is the reason funnel denominators here have never been
            // trustworthy — sub-second "optimizations" that no human could have
            // run were being counted as people who dropped out.
            self.transport = nil
        } else if BackendConfig.isPostHogEnabled,
                  let key = BackendConfig.postHogAPIKey,
                  let host = BackendConfig.postHogHost {
            self.transport = PostHogAnalyticsTransport(apiKey: key, host: host)
        } else {
            self.transport = nil
        }
        self.distinctIdProvider = distinctIdProvider ?? {
            if let userId = UserDefaults.standard.string(forKey: AnalyticsService.authenticatedUserIdKey),
               !userId.isEmpty {
                return userId
            }
            return AnalyticsService.anonymousSessionId()
        }
    }

    var isEnabled: Bool { transport != nil }

    /// Whether this process is an XCTest run.
    ///
    /// `XCTestConfigurationFilePath` is set by the test runner for both unit and
    /// UI test hosts, and is absent in a normally launched app, so it identifies
    /// a test run without the app target needing to know anything about the test
    /// bundle. Tests that want to assert on tracking inject their own transport,
    /// which takes precedence over this check.
    nonisolated static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    func setDistinctId(_ id: String) {
        UserDefaults.standard.set(id, forKey: Self.authenticatedUserIdKey)
        UserDefaults.standard.set(id, forKey: Self.distinctIdKey)
    }

    /// Clears the stored distinct ID so the next track call creates a fresh anonymous ID.
    func resetDistinctId() {
        UserDefaults.standard.removeObject(forKey: Self.distinctIdKey)
        UserDefaults.standard.removeObject(forKey: Self.anonymousSessionIdKey)
        UserDefaults.standard.removeObject(forKey: Self.authenticatedUserIdKey)
        UserDefaults.standard.removeObject(forKey: Self.internalTesterKey)
    }

    func prepareRestoredSession(userId: String, email: String?) {
        UserDefaults.standard.set(userId, forKey: Self.authenticatedUserIdKey)
        UserDefaults.standard.set(userId, forKey: Self.distinctIdKey)
        // `email` was already a parameter here and was simply never used, which
        // is most of why the founder's App Store installs read as clean users.
        Self.persistInternalTester(userId: userId, email: email)
    }

    /// Writes the internal-tester flag, never downgrading a `true`.
    ///
    /// Resolution inputs vary by call path — a restore has the session email, a
    /// launch argument has neither id nor email — so recomputing from scratch on
    /// every call could flip a known tester back to `false` and put their events
    /// into the clean cohort mid-session. Being internal is sticky until
    /// `resetDistinctId()` clears it at sign-out.
    nonisolated private static func persistInternalTester(userId: String?, email: String?) {
        if UserDefaults.standard.bool(forKey: internalTesterKey) { return }
        UserDefaults.standard.set(
            resolveInternalTester(userId: userId, email: email),
            forKey: internalTesterKey
        )
    }

    /// Restores analytics identity for a session, if that session is an account.
    ///
    /// The guard is the point. `prepareRestoredSession` repoints the distinct ID
    /// and sends no alias, so calling it for an *anonymous* session splits one
    /// guest into two unlinked PostHog people: launch one on the device ID, every
    /// later launch on the Supabase anonymous UUID. Guest funnels spanning a
    /// relaunch then show a cliff that never happened.
    ///
    /// A guest keeps the device-level distinct ID until they sign up, at which
    /// point `identifyAuthenticatedUser` aliases the two together.
    ///
    /// - Returns: whether the session was treated as an account identity.
    @discardableResult
    func prepareRestoredSessionIfAccount(_ session: AuthSession) -> Bool {
        guard session.isAccountSession else { return false }
        prepareRestoredSession(userId: session.userId, email: session.email)
        return true
    }

    func identifyAuthenticatedUser(userId: String, email: String?) {
        let anonymousId = Self.anonymousSessionId()
        let previousDistinctId = distinctIdProvider()
        UserDefaults.standard.set(userId, forKey: Self.authenticatedUserIdKey)
        UserDefaults.standard.set(userId, forKey: Self.distinctIdKey)
        Self.persistInternalTester(userId: userId, email: email)
        let isInternalTester = UserDefaults.standard.bool(forKey: Self.internalTesterKey)

        guard let transport else { return }
        let userProperties = Self.identityProperties(isInternalTester: isInternalTester)
        Task {
            do {
                if previousDistinctId != userId {
                    try await transport.alias(
                        previousDistinctId: previousDistinctId.isEmpty ? anonymousId : previousDistinctId,
                        userDistinctId: userId,
                        properties: Self.baseProperties
                    )
                }
                try await transport.identify(distinctId: userId, userProperties: userProperties)
            } catch {
                #if DEBUG
                print("Analytics identity update failed: \(error)")
                #endif
            }
        }
    }

    func track(_ event: AnalyticsEvent) {
        guard let transport else { return }
        let distinctId = distinctIdProvider()
        let payload = event.properties.merging(Self.baseProperties) { current, _ in current }
        // Guard PII at the call site — fire in debug builds so new event cases
        // are caught during development before any key ever reaches the network.
        assert(
            Set(payload.keys).isDisjoint(with: Self.forbiddenPropertyKeys),
            "[Analytics] Event '\(event.name)' contains a forbidden property key. Remove PII before shipping."
        )
        #if DEBUG
        print("Analytics captured: \(event.name)")
        #endif
        Task {
            do {
                try await transport.capture(
                    event: event.name,
                    properties: payload,
                    distinctId: distinctId
                )
            } catch {
                // Analytics must never block user flows.
                #if DEBUG
                print("Analytics transport failed for \(event.name): \(error)")
                #endif
            }
        }
    }

    nonisolated static func buildCapturePayload(
        apiKey: String,
        event: AnalyticsEvent,
        distinctId: String
    ) -> [String: Any] {
        [
            "api_key": apiKey,
            "event": event.name,
            "distinct_id": distinctId,
            "properties": eventProperties(for: event),
        ]
    }

    /// Event properties plus the person-scoped `$set` block.
    ///
    /// Kept in agreement with `PostHogAnalyticsTransport.withPersonScope`, which is
    /// what actually ships. Nothing in the app calls this builder today; it exists
    /// as the tested shape, and that divergence is itself worth knowing about.
    nonisolated static func eventProperties(for event: AnalyticsEvent) -> [String: Any] {
        PostHogAnalyticsTransport.withPersonScope(
            event.properties.merging(baseProperties) { current, _ in current }
        )
    }

    /// Person-scoped properties sent with **every** event, not only `$identify`.
    ///
    /// WP-63 story 5. `is_internal_tester` rides on every event as an event
    /// property, but the person property was only ever written through `$set` on
    /// `$identify` — and `$identify` fires only when a user authenticates.
    /// Measured on PostHog 270848 for 2026-03-30 → 2026-07-28: the flag was true
    /// on **108 persons** by event property and **3** by person property, because
    /// the internal testers are per-build sweeps that almost never sign in.
    ///
    /// Every saved "clean"/"founder-excluded" insight filters with
    /// `{"key": "is_internal_tester", "type": "person", "operator": "is_not"}`,
    /// so all of them were excluding 3 testers out of 108 and over-counting the
    /// clean population by roughly 40%.
    ///
    /// Setting it here rather than switching those insights to event-level
    /// filtering is deliberate: event-level exclusion splits a single person
    /// across both sides of a filter, which is the separate defect that
    /// corrupted the 2026-07-28 activation snapshot. The flag has to reach the
    /// person.
    ///
    /// This is forward-only. Events already ingested keep the person properties
    /// they had at ingest time under person-on-events, so historical reads must
    /// still aggregate the event property to the person.
    nonisolated static var personScopedProperties: [String: String] {
        ["is_internal_tester": currentInternalTesterValue() ? "true" : "false"]
    }

    nonisolated static func buildAliasPayload(
        apiKey: String,
        previousDistinctId: String,
        userDistinctId: String
    ) -> [String: Any] {
        [
            "api_key": apiKey,
            "event": "$create_alias",
            "distinct_id": previousDistinctId,
            "properties": baseProperties.merging(["alias": userDistinctId]) { current, _ in current },
        ]
    }

    nonisolated static func buildIdentifyPayload(
        apiKey: String,
        distinctId: String,
        isInternalTester: Bool
    ) -> [String: Any] {
        [
            "api_key": apiKey,
            "event": "$identify",
            "distinct_id": distinctId,
            "properties": [
                "$set": identityProperties(isInternalTester: isInternalTester),
            ],
        ]
    }

    nonisolated static var baseProperties: [String: String] {
        [
            "$lib": "resumely-ios-urlsession",
            "platform": "ios",
            "$os": "iOS",
            "app": "resumely_ios",
            "app_version": bundleString("CFBundleShortVersionString"),
            "marketing_version": bundleString("CFBundleShortVersionString"),
            "build_number": bundleString("CFBundleVersion"),
            "anonymous_session_id": anonymousSessionId(),
            "is_internal_tester": currentInternalTesterValue() ? "true" : "false",
        ]
    }

    nonisolated private static func identityProperties(isInternalTester: Bool) -> [String: String] {
        baseProperties.merging([
            "is_internal_tester": isInternalTester ? "true" : "false",
        ]) { _, new in new }
    }

    nonisolated private static func bundleString(_ key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "unknown"
    }

    nonisolated static func anonymousSessionId() -> String {
        if let existing = UserDefaults.standard.string(forKey: anonymousSessionIdKey),
           !existing.isEmpty {
            return existing
        }
        if UserDefaults.standard.string(forKey: authenticatedUserIdKey) == nil,
           let legacyDistinctId = UserDefaults.standard.string(forKey: distinctIdKey),
           !legacyDistinctId.isEmpty {
            UserDefaults.standard.set(legacyDistinctId, forKey: anonymousSessionIdKey)
            return legacyDistinctId
        }
        let created = UUID().uuidString
        UserDefaults.standard.set(created, forKey: anonymousSessionIdKey)
        return created
    }

    /// Whether this install belongs to the team rather than to a real user.
    ///
    /// The user-id allowlist alone did not work. `INTERNAL_TESTER_USER_IDS` was
    /// declared in `Config/Info.plist` but never defined in `Secrets.xcconfig`,
    /// so it shipped empty in every build — confirmed against the 1.4.9 (20)
    /// archive, whose `INTERNAL_TESTER_USER_IDS` is the empty string. With an
    /// empty set the only routes to `true` were DEBUG, a launch argument, and a
    /// TestFlight sandbox receipt, so the founder on an **App Store** build was
    /// recorded as a clean user. That is why a founder device walk landed in the
    /// activation cohort.
    ///
    /// Matching on email as well is what makes this durable. The app already has
    /// the address at sign-in, an email is stable and reviewable where a UUID is
    /// neither, and `normalizedEmail` folds `+` aliases into their base address —
    /// so one configured entry also covers every future `name+qa-whatever@…`
    /// account without a rebuild.
    nonisolated static func resolveInternalTester(userId: String?, email: String? = nil) -> Bool {
        #if DEBUG
        return true
        #else
        if ProcessInfo.processInfo.arguments.contains("--internal-tester") {
            return true
        }
        if ProcessInfo.processInfo.environment["RESUMELY_INTERNAL_TESTER"] == "1" {
            return true
        }
        if isRunningFromTestFlight {
            return true
        }
        if let userId, !userId.isEmpty, configuredInternalTesterUserIds.contains(userId) {
            return true
        }
        if let normalized = normalizedEmail(email),
           configuredInternalTesterEmails.contains(normalized) {
            return true
        }
        return false
        #endif
    }

    /// Lowercased, with any `+suffix` removed from the local part.
    ///
    /// `nadav.yigal+fable-qa@gmail.com` and `nadav.yigal@gmail.com` are the same
    /// human and must resolve alike; QA accounts here are created as plus
    /// aliases, and a list that had to name each one would drift out of date the
    /// first time someone made another.
    nonisolated static func normalizedEmail(_ email: String?) -> String? {
        guard let email else { return nil }
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, let atIndex = trimmed.firstIndex(of: "@") else { return nil }
        let local = String(trimmed[trimmed.startIndex..<atIndex])
        let domain = String(trimmed[atIndex...])
        let base = local.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        guard !base.isEmpty else { return nil }
        return base + domain
    }

    nonisolated private static func currentInternalTesterValue() -> Bool {
        if resolveInternalTester(userId: UserDefaults.standard.string(forKey: authenticatedUserIdKey)) {
            return true
        }
        return UserDefaults.standard.bool(forKey: internalTesterKey)
    }

    nonisolated private static var isRunningFromTestFlight: Bool {
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    }

    nonisolated private static var configuredInternalTesterUserIds: Set<String> {
        parsedInfoList("INTERNAL_TESTER_USER_IDS")
    }

    /// Configured internal-tester addresses, normalised the same way the incoming
    /// address is, so `+` aliases match without being listed individually.
    nonisolated private static var configuredInternalTesterEmails: Set<String> {
        Set(parsedInfoList("INTERNAL_TESTER_EMAILS").compactMap { normalizedEmail($0) })
    }

    /// Reads a comma/space/newline separated list out of the Info dictionary.
    ///
    /// The `$(` check matters: an xcconfig variable that is declared in
    /// `Config/Info.plist` but never defined resolves to the literal
    /// `$(NAME)`, and treating that as a single list entry would make the
    /// allowlist quietly match nothing. It is also why this returns empty rather
    /// than crashing — but see `assertInternalTesterConfigIsUsable`, which makes
    /// the empty case audible instead of silent.
    nonisolated private static func parsedInfoList(_ key: String) -> Set<String> {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !raw.contains("$(") else { return [] }
        return Set(
            raw.split { character in
                character == "," || character == "\n" || character == " "
            }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        )
    }

    /// Surfaces the failure mode that caused this bug: both allowlists empty in a
    /// build where nothing else marks the install internal.
    ///
    /// It shipped for months because an unset allowlist looks identical to "no
    /// testers are using this build". Loud in DEBUG, a log line otherwise —
    /// never fatal, because a misconfigured allowlist must not take the app down.
    nonisolated static func assertInternalTesterConfigIsUsable() {
        guard configuredInternalTesterUserIds.isEmpty,
              configuredInternalTesterEmails.isEmpty else { return }
        let message = """
        Analytics: INTERNAL_TESTER_USER_IDS and INTERNAL_TESTER_EMAILS are both \
        empty. Team installs will be counted as real users in every activation \
        metric. Define them in Secrets.xcconfig.
        """
        #if DEBUG
        print("⚠️ \(message)")
        #else
        NSLog("%@", message)
        #endif
    }

    nonisolated static let forbiddenPropertyKeys: Set<String> = [
        "email", "name", "resume", "job", "job_description", "resume_text", "file_name",
    ]
}

/// `onboarding_started` once per install (pricing v2 funnel, step 1).
enum OnboardingStartedOnce {
    static let key = "analytics_onboarding_started"

    /// Runs at app start, before any event of this launch. An install that
    /// already has an analytics id was used before this build, so it is not a
    /// new user and never sends `onboarding_started` (second-model on #226).
    static func markExistingInstall(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: key) else { return }
        let priorIdentity = [
            AnalyticsService.distinctIdKey,
            AnalyticsService.anonymousSessionIdKey,
            AnalyticsService.authenticatedUserIdKey,
        ].contains { !(defaults.string(forKey: $0) ?? "").isEmpty }
        if priorIdentity { defaults.set(true, forKey: key) }
    }

    @MainActor
    static func trackIfFirst(
        entry: String,
        defaults: UserDefaults = .standard,
        analytics: AnalyticsService = .shared
    ) {
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        analytics.track(.onboardingStarted(entry: entry))
    }
}
