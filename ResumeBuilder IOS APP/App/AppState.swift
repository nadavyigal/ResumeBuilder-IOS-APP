import Foundation
import Observation

struct ExportCompletionRecord: Codable, Sendable, Equatable {
    let optimizationId: String
    let exportedAt: Date
}

struct SavedResumeLinkRecord: Codable, Sendable, Equatable {
    let optimizationId: String
    let resume: SavedResume
    let savedAt: Date
}

struct SecondJobRequest: Identifiable, Sendable, Equatable {
    let id: UUID
    let previousOptimizationId: String
    let savedResume: SavedResume?
}

struct SubmitPackageCachedScreeningAnswer: Codable, Sendable, Equatable, Identifiable {
    let id: Int
    let question: String
    let answer: String
    let evidenceUsed: [String]
    let confidenceNote: String?
}

/// The one durable record of what has been produced for an optimization. Expert writes
/// it as soon as a run completes, Export reads it to assemble the application package,
/// and Submit reuses it instead of regenerating the same artifacts.
///
/// The run ids are optional because records persisted before the export-package work
/// have none; a record with text but no run id is still usable, it just cannot be
/// re-applied server-side.
struct SubmitPackageCacheRecord: Codable, Sendable, Equatable {
    let optimizationId: String
    let sourceURLString: String?
    let coverLetterText: String?
    let screeningAnswers: [SubmitPackageCachedScreeningAnswer]
    let savedAt: Date
    let coverLetterRunId: String?
    let coverLetterSelectionIndex: Int?
    let screeningRunId: String?

    var hasCoverLetter: Bool {
        coverLetterText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    var hasScreeningAnswers: Bool {
        !screeningAnswers.isEmpty
    }
}

enum OptimizationRecoveryState: Sendable, Equatable {
    case idle
    case loading
    case ready
    case recovered
    case empty
    case failed
}

@Observable
@MainActor
final class AppState {
    private var storedSession: AuthSession?
    @ObservationIgnored private var sessionGeneration: UInt64 = 0
    // Remounts account-owned navigation and view models when leaving an account.
    private(set) var accountContentGeneration = 0

    /// Explicit session installation is a new sign-in boundary, even when
    /// the same account and credentials are installed after signing out.
    var session: AuthSession? {
        get { storedSession }
        set { installSession(newValue, keepingContent: false) }
    }

    /// `keepingContent` is only for a guest whose work the server has just moved
    /// to this account: same person, new user id.
    private func installSession(_ newValue: AuthSession?, keepingContent: Bool) {
        sessionGeneration &+= 1
        refreshTask?.cancel()
        refreshTask = nil
        let previousSession = storedSession
        storedSession = newValue
        guard let previousSession, previousSession.userId != newValue?.userId else { return }
        if keepingContent {
            // Saved under the guest's id; a relaunch restores it only for its owner.
            let optimizationId = latestOptimizationId
            latestOptimizationId = optimizationId
            return
        }
        clearAccountContent()
        if previousSession.isAccountSession {
            accountContentGeneration &+= 1
        }
    }
    var pendingSharedJobURL: URL?
    /// Bumped by `resumebuilder://signin` (the web reset page's "Open the
    /// Resumely app" button) while signed out. The tab view switches to Me and
    /// Me opens its sign-in sheet. A counter, not a flag, so neither view has to
    /// clear it before the other has seen it.
    private(set) var signInRequestCount = 0
    var anonymousATSSessionId: String?
    var creditsBalance: Int = 0
    @ObservationIgnored private var creditsReadGeneration: UInt64 = 0
    /// Pro as the server last reported it; nil before the first read or
    /// signed out.
    var subscription: SubscriptionStatus?
    /// The credits read started by the last export that spent something. The
    /// unlock reply has no Pro fair-use count, so the plan is read again
    /// without holding up the file. Kept so tests can wait for it.
    @ObservationIgnored var creditsRefreshAfterExport: Task<Void, Never>?
    var resumeSectionsNeedRefresh: Bool = false
    var resumePreviewRefreshToken: Int = 0
    var applicationsRefreshToken: Int = 0
    private(set) var pendingSecondJobRequest: SecondJobRequest?
    var hasBootstrappedSession = false
    var exportCompletion: ExportCompletionRecord?
    private(set) var latestOptimization: OptimizationHistoryItem?
    private(set) var optimizationRecoveryState: OptimizationRecoveryState = .idle
    private var optimizationJobURLs: [String: String] = [:]
    /// optimizationId -> reviewId, so the résumé can find the review that explains it.
    private var optimizationReviewIds: [String: String] = [:]
    private var submitPackageRecords: [String: SubmitPackageCacheRecord] = [:]
    private var savedResumeRecords: [String: SavedResumeLinkRecord] = [:]
    private var completedATSImprovementIds: Set<String> = []
    private var latestOptimizationStorage: String?
    private var optimizationRecoveryGeneration = 0

    /// Real, in-session signals for the locked-tab teaser checklists (Optimized/Design/Expert).
    /// Not persisted across launches — only tracks progress made in the current session,
    /// since there is no durable pre-optimization resume/job state yet.
    var hasUploadedResumeThisSession = false
    var hasAddedJobThisSession = false

    nonisolated static let latestOptimizationKey = "latest_optimization_id"
    nonisolated static let exportCompletionKey = "last_export_completion"
    nonisolated static let anonymousConversionPendingKey = "anonymous_conversion_pending"
    nonisolated static let optimizationJobURLsKey = "optimization_job_urls"
    nonisolated static let optimizationReviewIdsKey = "optimization_review_ids"
    nonisolated static let submitPackageRecordsKey = "submit_package_records"
    nonisolated static let savedResumeRecordsKey = "saved_resume_records"
    nonisolated static let completedATSImprovementIdsKey = "completed_ats_improvement_ids"

    var latestOptimizationId: String? {
        get { latestOptimizationStorage }
        set {
            let normalized = Self.normalizedOptimizationId(newValue)
            let didChange = latestOptimizationStorage != normalized
            latestOptimizationStorage = normalized
            if didChange {
                optimizationRecoveryGeneration &+= 1
                if optimizationRecoveryState == .loading {
                    optimizationRecoveryState = .idle
                }
            }
            if didChange, latestOptimization?.id != normalized {
                latestOptimization = nil
            }
            if let normalized, let owner = session?.userId {
                UserDefaults.standard.set(["id": normalized, "owner": owner], forKey: Self.latestOptimizationKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.latestOptimizationKey)
            }
        }
    }

    let apiClient: APIClient
    private let optimizationHistoryService: any OptimizationHistoryServiceProtocol
    private let authClient: any AuthClient
    private let consentCenter: AIConsentCenter
    private let guestTransferStore: any GuestTransferStore
    private let anonymousSessionKey = "anonymous_ats_session_id"
    private var refreshTask: Task<String, Error>?
    @ObservationIgnored private var signInAttempt: UInt64 = 0
    @ObservationIgnored private var isRetryingGuestWork = false
    @ObservationIgnored private(set) var pendingGuestWorkTask: Task<Void, Never>?

    init(
        optimizationHistoryService: any OptimizationHistoryServiceProtocol = OptimizationHistoryService(),
        authClient: any AuthClient = AuthService.shared,
        consentCenter: AIConsentCenter = .shared,
        apiClient: APIClient = RuntimeServices.sharedAPIClient,
        guestTransferStore: any GuestTransferStore = KeychainGuestTransferStore()
    ) {
        self.guestTransferStore = guestTransferStore
        self.apiClient = apiClient
        self.optimizationHistoryService = optimizationHistoryService
        self.authClient = authClient
        self.consentCenter = consentCenter
        consentCenter.serverRecorder = { [weak self] store in
            guard let self else { return false }
            return await self.recordAIConsentGrant(store)
        }
    }

    /// Whether the user has a **real account**.
    ///
    /// Every UI branch in the app keys off this, so an anonymous session must
    /// not read as authenticated. If it did, a guest would silently receive the
    /// entire signed-in experience — Profile as an account, History, "Analyze my
    /// resume" instead of "Run Free Match Check" — without the export cap and
    /// registration ask that the funnel design pairs that experience with.
    ///
    /// Use `hasSession` when the question is "can I call the API", not "is this
    /// a signed-in user".
    var isAuthenticated: Bool {
        session?.isAccountSession == true
    }

    /// Whether a usable bearer token exists, from a real account **or** an
    /// anonymous session. This is the correct gate for making API calls.
    var hasSession: Bool {
        session != nil
    }

    /// Whether this user can run the full optimize pipeline.
    ///
    /// True for anonymous sessions as well as real accounts: the pipeline needs
    /// a bearer token and an `auth.uid()`, both of which an anonymous session
    /// provides, and every RLS policy is `auth.uid() = user_id` regardless of
    /// how the identity was created.
    ///
    /// Distinct from `isAuthenticated`, which answers "is this a real account"
    /// and still governs Profile, History and the account-identity surfaces. A
    /// guest optimizing is not a guest who has signed up.
    var canOptimize: Bool {
        hasSession
    }

    func bootstrap() {
        session = authClient.restoreSession()
        // Account sessions only — the guard lives in the analytics service so it
        // is testable, and is load-bearing: identifying an anonymous session here
        // splits one guest into two unlinked PostHog people.
        if let session {
            AnalyticsService.shared.prepareRestoredSessionIfAccount(session)
            // 1.5.4 installs can already hold a guest yes next to a saved
            // anonymous session; the sign-in path below never runs for them
            // (#204, Codex on PR #205). Anonymous only, never an account.
            if !session.isAccountSession {
                consentCenter.carryGuestConsent(toAnonymousUserId: session.userId)
            }
        }
        anonymousATSSessionId = UserDefaults.standard.string(forKey: anonymousSessionKey)
        // Legacy bare IDs have no verified owner. Recover those from account
        // history instead of exposing them while the history request is pending.
        let savedOptimization = UserDefaults.standard.dictionary(forKey: Self.latestOptimizationKey)
        if let owner = session?.userId, savedOptimization?["owner"] as? String == owner {
            latestOptimizationId = savedOptimization?["id"] as? String
        } else {
            latestOptimizationId = nil
        }
        exportCompletion = Self.loadExportCompletion()
        optimizationJobURLs = Self.loadOptimizationJobURLs()
        optimizationReviewIds = Self.loadOptimizationReviewIds()
        submitPackageRecords = Self.loadSubmitPackageRecords()
        savedResumeRecords = Self.loadSavedResumeRecords()
        completedATSImprovementIds = Self.loadCompletedATSImprovementIds()
    }

    func bootstrapAndRefreshSession() async {
        bootstrap()
        await refreshSessionIfNeeded()
        if UserDefaults.standard.bool(forKey: Self.anonymousConversionPendingKey) {
            await convertAnonymousSessionIfNeeded()
        }
        await reconcileLatestOptimization(retryingGuestWork: false)
        hasBootstrappedSession = true
        // After the launch gate too: a slow move must not hold the spinner.
        pendingGuestWorkTask = Task {
            guard await retryPendingGuestWork(includingMoved: true) else { return }
            await reconcileLatestOptimization(retryingGuestWork: false)
        }
        // Best-effort and after the launch gate: a slow consent endpoint must
        // not hold the spinner (Codex on 18eadd3). It retries on the next send.
        Task { await consentCenter.flushServerRecordIfNeeded() }
        // A purchase paid but not granted (crash, offline) is re-sent now.
        startStoreKitObservation()

        // Deliberately after `hasBootstrappedSession`. Anonymous sign-in is a
        // network round trip, and `RootView` shows nothing but a spinner until
        // that flag flips — so awaiting it before render means a slow or stalled
        // request holds the user on a blank launch screen for as long as the
        // request takes. Establishing it here lets the UI come up immediately;
        // `canOptimize` flips when the session lands, and the optimize CTA is
        // several taps away in every flow, so it is always there in time.
        await establishAnonymousSessionIfNeeded()
    }

    /// Gives a guest a Supabase anonymous session, so their work sits behind a
    /// real `auth.uid()` from first launch.
    ///
    /// That `auth.uid()` is what lets a guest satisfy `supabase.auth.getUser()`
    /// on the API routes and the `auth.uid() = user_id` RLS policies, with no
    /// endpoint or policy changes. Signing in later returns a **different**
    /// `user_id`, so `setSession` asks the server to move the guest's work.
    ///
    /// Deliberately does **not** make `isAuthenticated` true: an anonymous
    /// session is a credential, not an account, and the UI keeps treating the
    /// user as a guest until the funnel design's cap and registration ask ship.
    ///
    /// Failure is non-fatal by design. With anonymous sign-ins disabled on the
    /// project, or the device offline at launch, the app behaves exactly as it
    /// does today and the next launch retries.
    func establishAnonymousSessionIfNeeded() async {
        guard session == nil else { return }
        do {
            let anonymous = try await authClient.signInAnonymously()
            session = anonymous
            // A guest who agreed before this session existed is not asked again
            // (#204). Anonymous only: a real account is asked (5.1.2(i)).
            if !anonymous.isAccountSession {
                consentCenter.carryGuestConsent(toAnonymousUserId: anonymous.userId)
                await consentCenter.flushServerRecordIfNeeded()
            }
            AnalyticsService.shared.track(.anonymousSessionStarted)
        } catch AuthServiceError.anonymousSignInDisabled {
            // Expected while the Supabase provider is off. Not worth surfacing.
        } catch {
            // Offline or transient. Guest mode still works unauthenticated.
        }
    }

    func handleIncomingURL(_ url: URL) {
        if DeepLinkRouter.isSignInLink(url) {
            // Already signed in: nothing to open.
            if !isAuthenticated { signInRequestCount &+= 1 }
            return
        }
        if let sharedURL = DeepLinkRouter.parseSharedJobURL(from: url) {
            pendingSharedJobURL = sharedURL
        }
    }

    /// Only a real email account has a password to change. Apple sign-in and
    /// guests do not, so the Me tab hides the row for them.
    var canChangePassword: Bool {
        guard isAuthenticated, let token = session?.accessToken else { return false }
        return JWTDecoder.hasEmailPasswordIdentity(from: token)
    }

    /// Sets a new password for the signed-in account. The session stays valid.
    ///
    /// Bound to the account that started it: a sign-out and sign-in to another
    /// account while the first request is out must not let the 401 retry
    /// change the new account's password (CodeRabbit on 083ef5c, same rule as
    /// `recordAIConsentGrant`).
    func changePassword(_ newPassword: String) async throws {
        guard let accountId = session?.userId else { throw APIClientError.unauthorized }
        let generation = sessionGeneration
        try await callWithFreshToken { token in
            guard self.sessionGeneration == generation,
                  self.session?.userId == accountId, self.session?.accessToken == token else {
                throw APIClientError.unauthorized
            }
            try await self.authClient.updatePassword(accessToken: token, newPassword: newPassword)
        }
    }

    func signOut() {
        authClient.clearSession()
        if session == nil { clearAccountContent() }
        session = nil
        // Consent to send data to OpenAI belongs to the person who gave it.
        consentCenter.clearAll()
        AnalyticsService.shared.resetDistinctId()
    }

    private func clearAccountContent() {
        invalidateCreditsReads()
        optimizationRecoveryGeneration &+= 1
        creditsBalance = 0
        subscription = nil
        latestOptimizationId = nil
        latestOptimization = nil
        optimizationRecoveryState = .idle
        exportCompletion = nil
        optimizationJobURLs = [:]
        optimizationReviewIds = [:]
        submitPackageRecords = [:]
        savedResumeRecords = [:]
        completedATSImprovementIds = []
        pendingSecondJobRequest = nil
        UserDefaults.standard.removeObject(forKey: Self.exportCompletionKey)
        UserDefaults.standard.removeObject(forKey: Self.optimizationJobURLsKey)
        UserDefaults.standard.removeObject(forKey: Self.optimizationReviewIdsKey)
        UserDefaults.standard.removeObject(forKey: Self.submitPackageRecordsKey)
        UserDefaults.standard.removeObject(forKey: Self.savedResumeRecordsKey)
        UserDefaults.standard.removeObject(forKey: Self.completedATSImprovementIdsKey)
        // The fit floor is a display guarantee for one person's journey. Left
        // in place it would float the next account's first score to whatever
        // this one reached (WP-45 D7).
        FitBaselineStore.shared.clear()
        hasUploadedResumeThisSession = false
        hasAddedJobThisSession = false
    }

    /// Deletes the account server-side, then clears all local state.
    func deleteAccount() async throws {
        try await callWithFreshToken { token in
            try await self.authClient.deleteAccount(accessToken: token)
        }
        AnalyticsService.shared.track(.accountDeleted)
        if let accountId = session?.userId {
            guestTransferStore.save(guestTransferStore.load().filter { $0.accountId != accountId })
        }
        signOut()
    }

    func markExportComplete(for optimizationId: String) {
        let record = ExportCompletionRecord(optimizationId: optimizationId, exportedAt: Date())
        exportCompletion = record
        if let data = try? JSONEncoder().encode(record) {
            UserDefaults.standard.set(data, forKey: Self.exportCompletionKey)
        }
    }

    func isExportComplete(for optimizationId: String?) -> Bool {
        guard let optimizationId, let exportCompletion else { return false }
        return exportCompletion.optimizationId == optimizationId
    }

    func rememberSavedResume(_ resume: SavedResume, for optimizationId: String) {
        guard !optimizationId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        savedResumeRecords[optimizationId] = SavedResumeLinkRecord(
            optimizationId: optimizationId,
            resume: resume,
            savedAt: Date()
        )
        if let data = try? JSONEncoder().encode(savedResumeRecords) {
            UserDefaults.standard.set(data, forKey: Self.savedResumeRecordsKey)
        }
    }

    func savedResumeRecord(for optimizationId: String?) -> SavedResumeLinkRecord? {
        guard let optimizationId else { return nil }
        return savedResumeRecords[optimizationId]
    }

    func markATSImprovementComplete(for optimizationId: String) {
        let normalized = optimizationId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        completedATSImprovementIds.insert(normalized)
        UserDefaults.standard.set(
            Array(completedATSImprovementIds).sorted(),
            forKey: Self.completedATSImprovementIdsKey
        )
    }

    func hasCompletedATSImprovement(for optimizationId: String?) -> Bool {
        guard let optimizationId else { return false }
        let normalized = optimizationId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return false }
        return completedATSImprovementIds.contains(normalized)
    }

    func requestSecondJob(from optimizationId: String) {
        guard !optimizationId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        pendingSecondJobRequest = SecondJobRequest(
            id: UUID(),
            previousOptimizationId: optimizationId,
            savedResume: savedResumeRecord(for: optimizationId)?.resume
        )
    }

    func completeSecondJobRequest(_ requestId: UUID) {
        guard pendingSecondJobRequest?.id == requestId else { return }
        pendingSecondJobRequest = nil
    }

    func rememberJobURL(_ urlString: String?, for optimizationId: String) {
        let trimmed = urlString?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !optimizationId.isEmpty, !trimmed.isEmpty else { return }
        optimizationJobURLs[optimizationId] = trimmed
        if let data = try? JSONEncoder().encode(optimizationJobURLs) {
            UserDefaults.standard.set(data, forKey: Self.optimizationJobURLsKey)
        }
    }

    func jobURL(for optimizationId: String?) -> String? {
        guard let optimizationId else { return nil }
        return optimizationJobURLs[optimizationId]
    }

    /// Remembers which review produced an optimization.
    ///
    /// Needed since the Optimization Review screen left the happy path: the
    /// before/after detail it used to show now lives in Resume Diagnosis, which
    /// is addressed by `optimizationId`, while the review envelope that holds
    /// that detail is addressed by `reviewId`. Without this mapping the résumé
    /// can be shown but never explained.
    func rememberReviewId(_ reviewId: String, for optimizationId: String) {
        let trimmed = reviewId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !optimizationId.isEmpty, !trimmed.isEmpty else { return }
        optimizationReviewIds[optimizationId] = trimmed
        if let data = try? JSONEncoder().encode(optimizationReviewIds) {
            UserDefaults.standard.set(data, forKey: Self.optimizationReviewIdsKey)
        }
        #if DEBUG
        print("🔗 [REVIEWMAP] stored review=\(trimmed) for optimization=\(optimizationId)")
        #endif
    }

    func reviewId(for optimizationId: String?) -> String? {
        guard let optimizationId else {
            #if DEBUG
            print("🔗 [REVIEWMAP] lookup with nil optimizationId")
            #endif
            return nil
        }
        let found = optimizationReviewIds[optimizationId]
        #if DEBUG
        print("🔗 [REVIEWMAP] lookup optimization=\(optimizationId) → \(found ?? "nil") (known: \(optimizationReviewIds.count))")
        #endif
        return found
    }

    func rememberSubmitPackage(
        for optimizationId: String,
        sourceURLString: String?,
        coverLetterText: String?,
        screeningAnswers: [SubmitPackageCachedScreeningAnswer],
        coverLetterRunId: String? = nil,
        coverLetterSelectionIndex: Int? = nil,
        screeningRunId: String? = nil
    ) {
        guard !optimizationId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let existing = submitPackageRecords[optimizationId]
        let trimmedSourceURL = sourceURLString?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCoverLetter = coverLetterText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = SubmitPackageCacheRecord(
            optimizationId: optimizationId,
            sourceURLString: trimmedSourceURL?.isEmpty == false ? trimmedSourceURL : nil,
            coverLetterText: trimmedCoverLetter?.isEmpty == false ? trimmedCoverLetter : nil,
            screeningAnswers: screeningAnswers,
            savedAt: Date(),
            coverLetterRunId: coverLetterRunId ?? existing?.coverLetterRunId,
            coverLetterSelectionIndex: coverLetterSelectionIndex ?? existing?.coverLetterSelectionIndex,
            screeningRunId: screeningRunId ?? existing?.screeningRunId
        )
        submitPackageRecords[optimizationId] = record
        if let sourceURLString = record.sourceURLString {
            rememberJobURL(sourceURLString, for: optimizationId)
        }
        persistSubmitPackageRecords()
    }

    /// Records expert artifacts the moment a run produces them, without disturbing
    /// anything another surface already stored.
    ///
    /// `nil` means "leave whatever is there"; a value replaces it. Empty text and empty
    /// answer lists are treated as `nil` rather than as erasures, so a run that produced
    /// nothing can never make Export advertise an artifact it cannot deliver — and never
    /// leaves behind an empty record that reads as "artifacts exist".
    func rememberExpertArtifacts(
        for optimizationId: String,
        coverLetterText: String? = nil,
        coverLetterRunId: String? = nil,
        coverLetterSelectionIndex: Int? = nil,
        screeningAnswers: [SubmitPackageCachedScreeningAnswer]? = nil,
        screeningRunId: String? = nil
    ) {
        guard !optimizationId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let existing = submitPackageRecords[optimizationId]

        let trimmedCoverLetter = coverLetterText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let incomingCoverLetter = trimmedCoverLetter?.isEmpty == false ? trimmedCoverLetter : nil
        let incomingAnswers = screeningAnswers?.isEmpty == false ? screeningAnswers : nil

        let mergedCoverLetter = incomingCoverLetter ?? existing?.coverLetterText
        let mergedAnswers = incomingAnswers ?? existing?.screeningAnswers ?? []

        // Nothing to remember and nothing already remembered: write no record at all.
        guard mergedCoverLetter != nil || !mergedAnswers.isEmpty else { return }

        submitPackageRecords[optimizationId] = SubmitPackageCacheRecord(
            optimizationId: optimizationId,
            sourceURLString: existing?.sourceURLString,
            coverLetterText: mergedCoverLetter,
            screeningAnswers: mergedAnswers,
            savedAt: Date(),
            coverLetterRunId: incomingCoverLetter == nil
                ? existing?.coverLetterRunId
                : (coverLetterRunId ?? existing?.coverLetterRunId),
            coverLetterSelectionIndex: incomingCoverLetter == nil
                ? existing?.coverLetterSelectionIndex
                : (coverLetterSelectionIndex ?? existing?.coverLetterSelectionIndex),
            screeningRunId: incomingAnswers == nil
                ? existing?.screeningRunId
                : (screeningRunId ?? existing?.screeningRunId)
        )
        persistSubmitPackageRecords()
    }

    func submitPackageRecord(for optimizationId: String?) -> SubmitPackageCacheRecord? {
        guard let optimizationId else { return nil }
        return submitPackageRecords[optimizationId]
    }

    private func persistSubmitPackageRecords() {
        if let data = try? JSONEncoder().encode(submitPackageRecords) {
            UserDefaults.standard.set(data, forKey: Self.submitPackageRecordsKey)
        }
    }

    private static func loadExportCompletion() -> ExportCompletionRecord? {
        guard let data = UserDefaults.standard.data(forKey: exportCompletionKey) else { return nil }
        return try? JSONDecoder().decode(ExportCompletionRecord.self, from: data)
    }

    private static func loadOptimizationJobURLs() -> [String: String] {
        guard let data = UserDefaults.standard.data(forKey: optimizationJobURLsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    private static func loadOptimizationReviewIds() -> [String: String] {
        guard let data = UserDefaults.standard.data(forKey: optimizationReviewIdsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    private static func loadSubmitPackageRecords() -> [String: SubmitPackageCacheRecord] {
        guard let data = UserDefaults.standard.data(forKey: submitPackageRecordsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: SubmitPackageCacheRecord].self, from: data)) ?? [:]
    }

    private static func loadSavedResumeRecords() -> [String: SavedResumeLinkRecord] {
        guard let data = UserDefaults.standard.data(forKey: savedResumeRecordsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: SavedResumeLinkRecord].self, from: data)) ?? [:]
    }

    private static func loadCompletedATSImprovementIds() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: completedATSImprovementIdsKey) ?? [])
    }

    func setSession(_ session: AuthSession) async {
        signInAttempt &+= 1
        let attempt = signInAttempt
        // A guest token refresh still in flight must not save the guest over
        // the account that sign-in has just put in the Keychain.
        sessionGeneration &+= 1
        refreshTask?.cancel()
        refreshTask = nil
        // Before the switch, so a finished résumé never leaves the screen.
        let guestWorkMoved = await moveGuestWork(to: session)
        // The move can take seconds. A newer sign-in wins. A sign-out here can only
        // be the guest's dead session, and must not cancel this sign-in.
        guard signInAttempt == attempt else { return }
        // Again, in case the guest's session was refreshed or cleared meanwhile.
        authClient.persistRefreshedSession(session)
        invalidateCreditsReads()
        optimizationRecoveryGeneration &+= 1
        optimizationRecoveryState = .idle
        installSession(session, keepingContent: guestWorkMoved)
        AnalyticsService.shared.identifyAuthenticatedUser(userId: session.userId, email: session.email)
        AnalyticsService.shared.track(.signInCompleted)
        await convertAnonymousSessionIfNeeded()
        await refreshCredits()
        await reconcileLatestOptimization()
        // A purchase left unfinished while signed out (or under another account)
        // is delivered as soon as its own account signs in.
        if session.isAccountSession {
            Task { await StoreKitManager.shared.retryUnfinishedTransactions() }
        }
    }

    /// Remembers the current guest's work, then tries to move it to `account`.
    /// Answers whether the guest on screen is now this account.
    private func moveGuestWork(to account: AuthSession) async -> Bool {
        guard account.isAccountSession, let guest = session,
              !guest.isAccountSession, guest.userId != account.userId else { return false }
        let pending = PendingGuestTransfer(
            accountId: account.userId,
            guestUserId: guest.userId,
            accessToken: guest.accessToken,
            refreshToken: guest.refreshToken,
            optimizationId: latestOptimizationId,
            reviewId: reviewId(for: latestOptimizationId)
        )
        // Saved first: sign-in has already replaced the guest's session in the
        // Keychain, so these tokens exist nowhere else.
        savePendingTransfer(pending)
        return await sendGuestWork(pending, accountToken: account.accessToken) && session?.userId == guest.userId
    }

    /// Sends the saved transfers of the signed-in account. Moved work can be
    /// newer than what is on screen, so the next reconcile reads history again.
    /// Answers whether that is needed.
    @discardableResult
    private func retryPendingGuestWork(includingMoved: Bool = false) async -> Bool {
        guard let account = session, account.isAccountSession else { return false }
        var movedAny = false
        let waiting = guestTransferStore.load().filter {
            $0.accountId == account.userId && (includingMoved || !$0.isMoved)
        }
        // Launch and the Me tab can both get here; a refresh token works once.
        guard !waiting.isEmpty, !isRetryingGuestWork else { return false }
        isRetryingGuestWork = true
        defer { isRetryingGuestWork = false }
        await refreshSessionIfNeeded()
        for pending in waiting {
            guard let current = session, current.userId == account.userId else { return false }
            guard await sendGuestWork(pending, accountToken: current.accessToken),
                  session?.userId == account.userId else { continue }
            if let optimizationId = pending.optimizationId, let reviewId = pending.reviewId {
                rememberReviewId(reviewId, for: optimizationId)
            }
            latestOptimizationId = nil
            latestOptimization = nil
            optimizationRecoveryGeneration &+= 1
            optimizationRecoveryState = .idle
            movedAny = true
        }
        return movedAny
    }

    /// Whether rows moved in this call. "Nothing to move" is not proof that this
    /// account owns the work, so it counts as done but not as moved. A temporary
    /// failure keeps the transfer for later.
    private func sendGuestWork(_ saved: PendingGuestTransfer, accountToken: String) async -> Bool {
        var pending = saved
        switch await transferGuestWork(&pending, accountToken: accountToken) {
        case .done(let movedRows):
            if saved.isMoved {
                removePendingTransfer(pending)
            } else {
                pending.isMoved = true
                savePendingTransfer(pending)
            }
            return movedRows
        case .refused:
            removePendingTransfer(pending)
            return false
        case .retryLater:
            return false
        }
    }

    private func savePendingTransfer(_ pending: PendingGuestTransfer) {
        guestTransferStore.save(guestTransferStore.load().filter { !$0.isSameTransfer(as: pending) } + [pending])
    }

    private func removePendingTransfer(_ pending: PendingGuestTransfer) {
        guestTransferStore.save(guestTransferStore.load().filter { !$0.isSameTransfer(as: pending) })
    }

    private enum GuestTransferOutcome { case done(movedRows: Bool), refused, retryLater }

    private func transferGuestWork(
        _ pending: inout PendingGuestTransfer,
        accountToken: String
    ) async -> GuestTransferOutcome {
        var needsRefresh = JWTDecoder.shouldRefresh(accessToken: pending.accessToken)
        var didRefresh = false
        while true {
            if needsRefresh {
                guard let refreshToken = pending.refreshToken else { return .refused }
                do {
                    let fresh = try await authClient.refreshSession(refreshToken: refreshToken)
                    guard fresh.userId == pending.guestUserId else { return .refused }
                    pending.accessToken = fresh.accessToken
                    pending.refreshToken = fresh.refreshToken
                    // The old refresh token is spent now.
                    savePendingTransfer(pending)
                    didRefresh = true
                } catch {
                    return shouldSignOutAfterRefreshFailure(error) ? .refused : .retryLater
                }
            }
            guard let response = try? await apiClient.postJSONResponse(
                endpoint: .guestWorkTransfer,
                body: ["guestToken": pending.accessToken],
                token: accountToken,
                timeout: 15
            ) else { return .retryLater }
            switch response.statusCode {
            case 200:
                let reply = try? JSONSerialization.jsonObject(with: response.data) as? [String: Any]
                switch reply?["status"] as? String {
                case "transferred": return .done(movedRows: true)
                case "nothing_to_transfer": return .done(movedRows: false)
                default: return .retryLater
                }
            case 410 where !didRefresh:
                // The phone's clock can be behind the server's.
                needsRefresh = true
            case 400, 403, 410:
                return .refused
            default:
                // Includes 404: the app can be live before the server route is.
                return .retryLater
            }
        }
    }

    func reconcileLatestOptimization(retryingGuestWork: Bool = true) async {
        guard isAuthenticated else {
            latestOptimization = nil
            optimizationRecoveryState = .idle
            return
        }
        // A guest's work that could not move at sign-in is tried again here: on
        // the Me tab and on Retry. Costs nothing when none is waiting.
        if retryingGuestWork { await retryPendingGuestWork() }
        guard isAuthenticated, optimizationRecoveryState != .loading else { return }
        if let latestOptimizationId,
           latestOptimization?.id == latestOptimizationId,
           optimizationRecoveryState == .ready || optimizationRecoveryState == .recovered {
            return
        }

        let localOptimizationId = latestOptimizationId
        let recoveryGeneration = optimizationRecoveryGeneration
        let recoveryUserId = session?.userId
        optimizationRecoveryState = .loading
        // Keep the persisted identifier until the server has answered. The setter writes
        // through to UserDefaults, so clearing it before an awaited request made a transient
        // network failure permanently orphan a completed optimization (WP-53).
        latestOptimization = nil

        do {
            let history = try await callWithFreshToken { token in
                try await self.optimizationHistoryService.list(token: token)
            }
            guard optimizationRecoveryGeneration == recoveryGeneration,
                  session?.userId == recoveryUserId,
                  latestOptimizationId == localOptimizationId else {
                return
            }
            let completed = history.filter(Self.isRecoverableOptimization)

            if let localOptimizationId,
               let localItem = completed.first(where: { $0.id == localOptimizationId }) {
                latestOptimizationId = localItem.id
                latestOptimization = localItem
                optimizationRecoveryState = .ready
                return
            }

            guard let recovered = completed.max(by: { $0.createdAt < $1.createdAt }) else {
                latestOptimizationId = nil
                latestOptimization = nil
                optimizationRecoveryState = .empty
                return
            }

            latestOptimizationId = recovered.id
            latestOptimization = recovered
            optimizationRecoveryState = .recovered
            AnalyticsService.shared.track(.optimizationStateRecovered(optimizationId: recovered.id))
        } catch {
            guard optimizationRecoveryGeneration == recoveryGeneration,
                  session?.userId == recoveryUserId,
                  latestOptimizationId == localOptimizationId else {
                return
            }
            // Restate the failure-path invariant defensively: a failed validation request
            // must never mutate the last known optimization identifier.
            latestOptimizationId = localOptimizationId
            latestOptimization = nil
            optimizationRecoveryState = .failed
            AnalyticsService.shared.track(
                .optimizationStateRecoveryFailed(
                    reason: FailureReason.reason(for: error),
                    errorCode: ExportFailureCode.code(for: error)
                )
            )
        }
    }

    func dismissOptimizationRecoveryNotice() {
        guard optimizationRecoveryState == .recovered else { return }
        optimizationRecoveryState = .ready
    }

    func storeAnonymousATSSessionId(_ sessionId: String?) {
        guard let sessionId, !sessionId.isEmpty else { return }
        anonymousATSSessionId = sessionId
        UserDefaults.standard.set(sessionId, forKey: anonymousSessionKey)
    }

    func clearPendingSharedJobURL() {
        pendingSharedJobURL = nil
    }

    func identityDebugSummary() -> String {
        apiClient.supabaseIdentityDebugSummary(session: session)
    }

    func convertAnonymousSessionIfNeeded() async {
        guard let token = session?.accessToken,
              let sessionId = anonymousATSSessionId else { return }
        do {
            let _: APIStatusResponse = try await apiClient.postJSON(
                endpoint: .convertAnonymousSession,
                body: ["sessionId": sessionId],
                token: token
            )
            anonymousATSSessionId = nil
            UserDefaults.standard.removeObject(forKey: anonymousSessionKey)
            UserDefaults.standard.set(false, forKey: Self.anonymousConversionPendingKey)
        } catch {
            UserDefaults.standard.set(true, forKey: Self.anonymousConversionPendingKey)
        }
    }

    func refreshSessionIfNeeded() async {
        guard let currentSession = session,
              currentSession.refreshToken != nil else { return }

        guard JWTDecoder.shouldRefresh(accessToken: currentSession.accessToken) else { return }

        await refreshAccessToken()
    }

    @discardableResult
    func refreshAccessToken() async -> String? {
        let generation = sessionGeneration
        if let existing = refreshTask {
            let token = try? await existing.value
            guard sessionGeneration == generation, !Task.isCancelled else { return nil }
            return token
        }

        guard let currentSession = session, let refreshToken = currentSession.refreshToken else {
            signOut()
            return nil
        }

        let task = Task<String, Error> { @MainActor in
            do {
                let newSession = try await self.authClient.refreshSession(refreshToken: refreshToken)
                try Task.checkCancellation()
                guard self.sessionGeneration == generation,
                      newSession.userId == currentSession.userId else {
                    throw APIClientError.unauthorized
                }
                // No suspension between validation, Keychain persistence and
                // installation. Refresh rotates credentials within this session;
                // explicit session assignments invalidate this generation.
                self.authClient.persistRefreshedSession(newSession)
                self.storedSession = newSession
                return newSession.accessToken
            } catch {
                if self.sessionGeneration == generation, !Task.isCancelled,
                   self.shouldSignOutAfterRefreshFailure(error) {
                    self.signOut()
                }
                throw error
            }
        }
        refreshTask = task
        defer {
            // An old task must not clear the replacement account's refresh.
            if sessionGeneration == generation { refreshTask = nil }
        }

        let token = try? await task.value
        guard sessionGeneration == generation, !Task.isCancelled else { return nil }
        return token
    }

    /// Best-effort. A failure leaves the local yes in place and retries on the next launch or send.
    ///
    /// The server stores the grant for whoever owns the token, so every attempt
    /// first checks that the signed-in account is still the one that agreed.
    /// `callWithFreshToken` would retry a 401 with the next account's token
    /// after a sign-out and sign-in (Codex P2 on 6a2347b).
    private func recordAIConsentGrant(_ store: AIConsentStore) async -> Bool {
        guard let grantedAt = store.consentedAt else { return false }
        let body = [
            "version": AIConsentStore.keyPrefix,
            "action": "grant",
            "clientRecordedAt": ISO8601DateFormatter().string(from: grantedAt),
        ]
        var stillTheConsentingAccount: Bool {
            AIConsentStore.identity(forUserId: session?.userId) == store.identity
        }
        func post(_ token: String) async throws {
            let _: AIConsentRecordResponse = try await apiClient.postJSON(
                endpoint: .aiConsentRecord, body: body, token: token
            )
        }

        guard stillTheConsentingAccount, let token = session?.accessToken else { return false }
        do {
            try await post(token)
            return true
        } catch APIClientError.unauthorized {
            guard stillTheConsentingAccount,
                  let freshToken = await refreshAccessToken(),
                  stillTheConsentingAccount else { return false }
            do {
                try await post(freshToken)
                return true
            } catch {
                return false
            }
        } catch {
            return false
        }
    }

    func callWithFreshToken<T>(_ work: (String) async throws -> T) async throws -> T {
        let generation = sessionGeneration
        guard let token = session?.accessToken else {
            throw APIClientError.unauthorized
        }

        let result: T
        do {
            result = try await work(token)
        } catch APIClientError.unauthorized {
            guard sessionGeneration == generation, !Task.isCancelled,
                  let freshToken = await refreshAccessToken(),
                  sessionGeneration == generation, !Task.isCancelled else {
                throw APIClientError.unauthorized
            }
            result = try await work(freshToken)
        }
        guard sessionGeneration == generation else { throw APIClientError.unauthorized }
        return result
    }

    /// An unlock or verified purchase supersedes reads made before that write,
    /// even if its follow-up credits request has not started yet.
    func applyCreditsBalance(_ balance: Int?) {
        invalidateCreditsReads()
        if let balance { creditsBalance = balance }
    }

    private func invalidateCreditsReads() {
        creditsReadGeneration &+= 1
    }

    func refreshCredits() async {
        // The server decides the export gate (StoreKit spec 11); the paywall
        // reports the balance read here.
        guard let token = session?.accessToken else { return }
        let requestedFor = session?.userId
        invalidateCreditsReads()
        let generation = creditsReadGeneration

        do {
            let response: CreditsResponse = try await apiClient.get(endpoint: .credits, token: token)
            // A reply for an account that signed out (or was replaced) while
            // the request was in flight must not land on the next one
            // (Codex on #226).
            guard session?.userId == requestedFor,
                  creditsReadGeneration == generation else { return }
            creditsBalance = response.balance
            subscription = response.subscription
        } catch {
            // Keep prior balance on transient failures.
        }
    }

    /// Reads the plan from the server and answers whether it is active. On a
    /// failed read the last known plan stands.
    func refreshPlanStatus() async -> Bool {
        await refreshCredits()
        return subscription?.active == true
    }

    private func shouldSignOutAfterRefreshFailure(_ error: Error) -> Bool {
        if error is URLError {
            return false
        }
        if let authError = error as? AuthServiceError {
            if case .invalidResponse = authError { return true }
            return authError.isAuthFailure
        }
        if case AuthServiceError.serverError(let message) = error {
            let lower = message.lowercased()
            return lower.contains("401") || lower.contains("unauthorized")
        }
        return false
    }

    private nonisolated static func normalizedOptimizationId(_ id: String?) -> String? {
        guard let trimmed = id?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              !trimmed.lowercased().hasPrefix("mock-") else {
            return nil
        }
        return trimmed
    }

    private nonisolated static func isRecoverableOptimization(_ item: OptimizationHistoryItem) -> Bool {
        guard normalizedOptimizationId(item.id) == item.id else { return false }
        return item.status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "completed"
    }
}

private struct AIConsentRecordResponse: Decodable {
    let recorded: Bool
}
