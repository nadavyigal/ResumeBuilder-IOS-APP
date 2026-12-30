import SwiftUI
import UniformTypeIdentifiers

/// V2 Home activation surface — guest-first upload → job → ATS/optimize funnel.
struct HomeTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(LocalizationManager.self) private var localization
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var scaledCompactTextSize: CGFloat = 10
    @Bindable var viewModel: TailorViewModel
    var onSwitchTab: (ResumlyTab) -> Void = { _ in }
    var onShowOptimizedPreview: (String) -> Void = { _ in }

    @State private var isImporterPresented = false
    @State private var journeyRoute: FirstSessionJourneyRoute?
    /// Load, ask about held lines ("Add only if true"), apply (G2b).
    @State private var phraseConfirmation = PhraseConfirmationFlow()
    @State private var diagnosisViewModel: ResumeDiagnosisViewModel? = nil
    @State private var showOnboarding = false
    @State private var showLibraryPicker = false
    @State private var saveDisplayName = ""
    @State private var libraryViewModel = ResumeLibraryViewModel()
    @State private var isImporterFlowActive = false
    @State private var appeared = false
    @State private var hasShortViewport = false
    @State private var didTrackUploadCTASeen = false
    @State private var didTrackJobInputSeen = false
    @State private var didTrackJobAdded = false
    @State private var jobInputValidationTrackingPolicy = JobInputValidationTrackingPolicy()
    @State private var isApplyingReview = false
    @State private var showFitCheck = false
    @State private var fitCheckViewModel = FitCheckViewModel()
    @State private var secondJobContext: String?
    @State private var jobInputMode: JobInputMode = .link
    /// The running check, so Cancel on the check screen can stop it.
    @State private var checkTask: Task<Void, Never>?
    /// Set by Cancel: the check screen closes at once, even if a request is still
    /// unwinding. Cleared when the next check starts.
    @State private var isCheckCancelled = false
    /// True from the check screen appearing until its dismissal has finished,
    /// including the closing animation that `isCheckScreenShown` cannot see.
    @State private var isCheckScreenOnScreen = false
    /// One check start at a time, through the consent wait (PR #200 review).
    @State private var checkStartLatch = CheckStartLatch()
    #if DEBUG
    @State private var isSmokeCheckScreenShown = false
    #endif
    @State private var showSampleCV = false
    /// "Now try with your CV" opens the picker once the sample sheet is gone.
    @State private var openPickerAfterSample = false
    @State private var showLinkedInHow = false
    @FocusState private var focusedJobField: JobField?

    /// Extracted from `body` purely for the Swift type-checker, which stopped
    /// being able to check the main expression in reasonable time once the fit
    /// check gained its `isApplying` argument. No behaviour change.
    ///
    /// The diagnosis outlives sign-in: it describes the résumé and job on screen,
    /// and authenticating changes neither.
    @ViewBuilder
    private var freeCheckResultSection: some View {
        if let atsResult = viewModel.atsResult {
            ScoreResultView(result: atsResult, isAuthenticated: appState.canOptimize)
                .transition(.scale(scale: 0.95).combined(with: .opacity))

            // Only for a user with no session at all. A guest holding an
            // anonymous session optimizes directly and never reaches this
            // free-check result, so offering them "Sign in to Optimize" would be
            // a wall in front of something they can already do.
            if !appState.canOptimize {
                privacyReassurance

                Button {
                    AnalyticsService.shared.track(.scoreScreenSignInTapped(
                        source: "home",
                        scoreBucket: AnalyticsEvent.scoreBucket(
                            for: atsResult.score?.overall ?? 0
                        )
                    ))
                    showOnboarding = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Sign in to Optimize")
                            .fontWeight(.bold)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .foregroundStyle(.white)
                    .background(AppGradients.cta, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }


    /// Extracted from `body` for the Swift type-checker, which could no longer
    /// check the main expression once the fit check gained its `isApplying`
    /// argument. Same switch, same views, no behaviour change.
    @ViewBuilder
    private func journeyDestination(for route: FirstSessionJourneyRoute) -> some View {
            switch route {
            case .optimizationReview(let reviewId):
                OptimizationReviewDestination(
                    reviewId: reviewId,
                    onAppliedOptimization: { optId in
                        FirstSessionJourneyTransition.completeApply(
                            optimizationId: optId,
                            persist: { optimizationId in
                                // Accepting mints the real optimization id. Carry the
                                // floor onto it from whichever identity held it, so the
                                // Optimized tab can find it (WP-45 D7).
                                FitBaselineStore.shared.carryForward(
                                    from: viewModel.uploadResponse?.resumeId,
                                    to: optimizationId,
                                    currentJobKey: FitBaselineStore.jobKey(for: JobInputPolicy.evaluate(description: viewModel.jobDescription, urlString: viewModel.jobDescriptionURL, destination: .publicCheck))
                                )
                                FitBaselineStore.shared.carryForward(
                                    from: reviewId,
                                    to: optimizationId
                                )
                                appState.latestOptimizationId = optimizationId
                                viewModel.recordAcceptedCheck(reviewId: reviewId, optimizationId: optimizationId)
                                appState.rememberJobURL(viewModel.jobDescriptionURL, for: optimizationId)
                                viewModel.pendingSaveResumeId = optimizationId
                                journeyRoute = nil
                            },
                            showPreview: onShowOptimizedPreview
                        )
                    }
                )
            case .fitCheck(let reviewId):
                OptimizeFitCheckView(
                    fit: viewModel.fitPreview,
                    jobTitle: nil,
                    // Accepting here is the approval. The Optimization Review
                    // screen no longer sits between this and the résumé, so
                    // every change is applied and the user lands on the
                    // finished résumé; what changed is explained on Resume
                    // Diagnosis, reached from there.
                    onAccept: { Task { await applyReviewAndLand(reviewId) } },
                    onEditTargetJob: { journeyRoute = nil },
                    isApplying: isApplyingReview
                )
            case .diagnosis:
                if let diagnosisViewModel {
                    ResumeDiagnosisView(
                        viewModel: diagnosisViewModel,
                        onImprove: {
                            journeyRoute = nil
                            self.diagnosisViewModel = nil
                            onSwitchTab(.optimized)
                        },
                        onEditTargetJob: {
                            journeyRoute = nil
                            self.diagnosisViewModel = nil
                        },
                        onAskExpert: {
                            journeyRoute = nil
                            self.diagnosisViewModel = nil
                            onSwitchTab(.expert)
                        }
                    )
                }
            }
    }

    private var activationState: HomeActivationState {
        HomeActivationState.derive(from: .init(
            hasResume: viewModel.selectedResumeName?.isEmpty == false,
            hasJob: jobInputEvaluation.isReady,
            // Drives which pipeline the headline promises, so it follows
            // canOptimize — a guest who can optimize must not be told to sign in
            // first. Account-identity surfaces still use isAuthenticated.
            isAuthenticated: appState.canOptimize,
            isOptimizing: viewModel.isOptimizing || viewModel.isRunningFreeATS || isApplyingReview,
            hasATSResult: viewModel.atsResult != nil,
            hasOptimizationId: appState.latestOptimizationId != nil,
            isExportComplete: appState.isExportComplete(for: appState.latestOptimizationId)
        ))
    }

    private enum ScrollAnchor {
        static let jobInput = "job-input"
        static let uploadFailure = "upload-failure"
    }

    private enum JobField: Hashable {
        case link
        case description
    }

    /// Which job input is open. The link is the default: most people have the
    /// post open already, and a link alone is enough for every destination.
    /// Text in the closed mode is kept, never cleared.
    private enum JobInputMode: Hashable {
        case link
        case description
    }

    private var usesCompactStart: Bool {
        !hasSelectedResume && (hasShortViewport || dynamicTypeSize.isAccessibilitySize)
    }

    private var usesCompactAccessibilityStart: Bool {
        usesCompactStart && dynamicTypeSize.isAccessibilitySize
    }

    private var compactTextSize: CGFloat { max(17, scaledCompactTextSize) }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bgPrimary.ignoresSafeArea()

                RadialGradient(
                    colors: [Theme.accent.opacity(0.14), .clear],
                    center: .top,
                    startRadius: 0,
                    endRadius: 400
                )
                .ignoresSafeArea()

                ScrollViewReader { scrollProxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            startContent

                            if viewModel.selectedResumeName?.isEmpty != false,
                               appState.isAuthenticated,
                               RuntimeFeatures.isResumeLibraryEnabled {
                                libraryButton
                            }

                            if !hasSelectedResume {
                                motivationStrip
                            }

                            if let uploadFailureReason = viewModel.uploadFailureReason {
                                UploadFailureView(
                                    reason: uploadFailureReason,
                                    filename: viewModel.failedResumeName,
                                    onChooseAnother: openUploadPicker,
                                    onTrySample: { showSampleCV = true }
                                )
                                .id(ScrollAnchor.uploadFailure)
                            }

                            if hasSelectedResume {
                                jobInputCard
                                    .id(ScrollAnchor.jobInput)
                                    .onAppear(perform: trackJobInputSeenIfNeeded)
                            }

                            if viewModel.errorMessage != nil, viewModel.uploadFailureReason == nil, viewModel.isConnectionError {
                                ConnectionLostView(onRetry: startCheck)
                            } else if let error = viewModel.errorMessage, viewModel.uploadFailureReason == nil,
                                      !(viewModel.needsPastedJobDescription && jobInputMode == .description) {
                                errorBanner(error)
                            }

                            freeCheckResultSection
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                    .onGeometryChange(for: Bool.self) { geometry in
                        // Portrait SE still uses the regular vertical size class.
                        geometry.size.height < 680
                    } action: { isShort in
                        hasShortViewport = isShort
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if showsCheckBar {
                            checkBar
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onChange(of: viewModel.selectedResumeName) { _, newName in
                        guard newName?.isEmpty == false else { return }
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 150_000_000)
                            scrollToJobInput(using: scrollProxy)
                        }
                    }
                    // The card sits under the upload card, below the fold on every phone.
                    .task(id: viewModel.uploadFailureReason) {
                        guard viewModel.uploadFailureReason != nil else { return }
                        try? await Task.sleep(for: .milliseconds(150))
                        guard !Task.isCancelled else { return }
                        scroll(to: ScrollAnchor.uploadFailure, using: scrollProxy)
                    }
                    .task(id: appState.pendingSecondJobRequest?.id) {
                        guard let request = appState.pendingSecondJobRequest else { return }
                        await prepareForSecondJob(request, using: scrollProxy)
                    }
                }
            }
            .navigationBarHidden(true)
            .onAppear {
                OnboardingStartedOnce.trackIfFirst(entry: appState.pendingSharedJobURL == nil ? "home" : "shared_job")
                viewModel.useSharedJobURLIfNeeded(from: appState)
                if viewModel.jobDescriptionURL.isEmpty, !viewModel.jobDescription.isEmpty {
                    jobInputMode = .description
                }
                #if DEBUG
                applySmokeJobInputIfRequested()
                applySmokeSheetsIfRequested()
                #endif
                if reduceMotion {
                    appeared = true
                } else {
                    withAnimation(.easeOut(duration: 0.55)) { appeared = true }
                }
            }
            .onChange(of: viewModel.needsPastedJobDescription) { _, needsPaste in
                if needsPaste { switchJobInputMode(to: .description) }
            }
            .sheet(isPresented: $showOnboarding) {
                NavigationStack {
                    OnboardingView(viewModel: OnboardingViewModel(appState: appState))
                }
            }
            .sheet(isPresented: $showSampleCV, onDismiss: {
                if openPickerAfterSample {
                    openPickerAfterSample = false
                    openUploadPicker()
                }
            }) {
                SampleCVSheet(onTryYours: { openPickerAfterSample = true })
            }
            .sheet(isPresented: $showLinkedInHow) {
                LinkedInHowSheet()
            }
            .sheet(isPresented: $showFitCheck) {
                NavigationStack {
                    FitCheckView(viewModel: fitCheckViewModel)
                }
            }
            .onChange(of: appState.isAuthenticated) { _, isAuthenticated in
                if isAuthenticated {
                    showOnboarding = false
                }
                // Authentication does not touch the résumé or job, so this keeps the
                // guest diagnosis on both sign-in and cancellation. Optimization is
                // never started here — the user chooses the next step.
                viewModel.invalidateGuestDiagnosisIfInputsChanged()
            }
            .sheet(isPresented: $showLibraryPicker) {
                SavedResumePickerSheet(
                    libraryViewModel: libraryViewModel,
                    onSelect: { localURL, displayName in
                        secondJobContext = nil
                        viewModel.useLibraryResume(localURL: localURL, displayName: displayName)
                        showLibraryPicker = false
                    }
                )
                .environment(appState)
            }
            .confirmationDialog(
                "Save this resume?",
                isPresented: $showSavePrompt,
                titleVisibility: .visible
            ) {
                Button("Save") {
                    if let id = viewModel.pendingSaveResumeId,
                       let token = appState.session?.accessToken {
                        let name = saveDisplayName.isEmpty ? (viewModel.selectedResumeName ?? NSLocalizedString("My Resume", comment: "")) : saveDisplayName
                        Task { await libraryViewModel.save(id: id, displayName: name, token: token) }
                    }
                    viewModel.pendingSaveResumeId = nil
                }
                Button("Not now", role: .cancel) {
                    viewModel.pendingSaveResumeId = nil
                }
            } message: {
                Text("Save to reuse on other jobs without re-uploading.")
            }
            .onChange(of: viewModel.pendingSaveResumeId) { _, _ in
                presentSavePromptIfReady()
            }
            .onChange(of: viewModel.selectedResumeName) { _, newName in
                if newName?.isEmpty == false {
                    appState.hasUploadedResumeThisSession = true
                }
            }
            .onChange(of: viewModel.jobDescription) { _, _ in
                trackJobAddedIfNeeded()
                viewModel.invalidateGuestDiagnosisIfInputsChanged()
            }
            .onChange(of: viewModel.jobDescriptionURL) { _, _ in
                trackJobAddedIfNeeded()
                viewModel.invalidateGuestDiagnosisIfInputsChanged()
            }
            .task(id: jobInputValidationTrackingKey) {
                guard viewModel.selectedResumeName?.isEmpty == false else { return }
                trackJobInputValidationIfNeeded()
            }
            .onChange(of: viewModel.selectedResumeURL) { _, _ in
                viewModel.invalidateGuestDiagnosisIfInputsChanged()
            }
            .fileImporter(
                isPresented: $isImporterPresented,
                allowedContentTypes: Self.resumeImportContentTypes,
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    markImporterResolved()
                    guard let url = urls.first else {
                        trackPickerCancelled()
                        return
                    }
                    viewModel.cachePickedFile(url: url, source: "home")
                case .failure(let error):
                    markImporterResolved()
                    if (error as NSError).code == NSUserCancelledError {
                        trackPickerCancelled()
                    } else {
                        viewModel.errorMessage = error.localizedDescription
                        AnalyticsService.shared.track(.resumeUploadErrorShown(errorCode: "picker_failure"))
                    }
                }
            }
            .onChange(of: isImporterPresented) { _, isPresented in
                guard !isPresented else { return }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    trackImporterCancellationIfNeeded()
                }
            }
            .navigationDestination(item: $journeyRoute) { route in
                journeyDestination(for: route)
            }
            .fullScreenCover(
                isPresented: Binding(get: { isCheckScreenShown }, set: { _ in }),
                // The save prompt waits for the check screen to finish closing.
                onDismiss: {
                    isCheckScreenOnScreen = false
                    presentSavePromptIfReady()
                }
            ) {
                checkScreen
                    .onAppear { isCheckScreenOnScreen = true }
            }
        }
        // On the stack itself, so it shows over the pushed fit check and on the
        // direct-apply path that has no fit check at all (PR #189 review).
        .phraseConfirmationSheet(phraseConfirmation) { pending, confirmed in
            Task { await applyConfirmedAndLand(pending, confirmed: confirmed) }
        }
    }

    @State private var showSavePrompt = false

    /// Resume import accepts PDF plus Word docs — the preflight/backend already
    /// support .docx, so restricting the picker to PDF silently blocked Word users (WP-18).
    static let resumeImportContentTypes: [UTType] = {
        var types: [UTType] = [.pdf]
        if let docx = UTType(filenameExtension: "docx") { types.append(docx) }
        if let doc = UTType(filenameExtension: "doc") { types.append(doc) }
        return types
    }()

    /// Tailoring needs 50 words; the public free check (no session, or the fit check
    /// when it is on) still needs 100 (`runAnalysis`, `prepareFitCheck`).
    private var jobInputEvaluation: JobInputPolicy.Evaluation {
        JobInputPolicy.evaluate(
            description: viewModel.jobDescription,
            urlString: viewModel.jobDescriptionURL,
            destination: .firstSession(canOptimize: appState.canOptimize, isFitCheckEnabled: BackendConfig.isFitCheckEnabled)
        )
    }

    private var hasJobInput: Bool {
        jobInputEvaluation.isReady
    }

    private var hasSelectedResume: Bool {
        viewModel.selectedResumeName?.isEmpty == false
    }

    /// The step the user is on now, for the "Step N of 3" line.
    private var currentStep: Int {
        if !hasSelectedResume { return 1 }
        return hasJobInput ? 3 : 2
    }

    /// A check run in this session for what is on screen. Not
    /// `latestOptimizationId`, which survives relaunch and marked "Match" done
    /// for a résumé and job that were never checked together.
    private var hasCheckedThisMatch: Bool {
        viewModel.atsResult != nil || viewModel.optimizationId != nil
    }

    private var jobInputValidationTrackingKey: String {
        let hasResume = viewModel.selectedResumeName?.isEmpty == false
        let reason = jobInputEvaluation.blockingReason?.analyticsValue ?? "ready"
        return "\(hasResume):\(reason)"
    }

    private func scrollToJobInput(using proxy: ScrollViewProxy) {
        scroll(to: ScrollAnchor.jobInput, using: proxy)
    }

    private func scroll(to anchorID: String, using proxy: ScrollViewProxy) {
        if reduceMotion {
            proxy.scrollTo(anchorID, anchor: .top)
        } else {
            withAnimation(.easeInOut(duration: 0.35)) {
                proxy.scrollTo(anchorID, anchor: .top)
            }
        }
    }

    @MainActor
    private func prepareForSecondJob(_ request: SecondJobRequest, using proxy: ScrollViewProxy) async {
        viewModel.prepareForAnotherJob()
        journeyRoute = nil
        diagnosisViewModel = nil
        showFitCheck = false
        didTrackJobAdded = false
        jobInputValidationTrackingPolicy = JobInputValidationTrackingPolicy()

        if let savedResume = request.savedResume {
            do {
                let localURL = try await appState.callWithFreshToken { token in
                    try await libraryViewModel.downloadToCache(resume: savedResume, token: token)
                }
                viewModel.useLibraryResume(
                    localURL: localURL,
                    displayName: savedResume.displayName ?? savedResume.filename
                )
            } catch {
                viewModel.errorMessage = NSLocalizedString("Couldn’t reuse your saved résumé. Choose it again to continue.", comment: "")
            }
        }

        if let resumeName = viewModel.selectedResumeName, !resumeName.isEmpty {
            secondJobContext = String(
                format: NSLocalizedString("Using %@. Add the next job to create a new match.", comment: ""),
                resumeName
            )
            try? await Task.sleep(nanoseconds: 150_000_000)
            jobInputMode = .link
            scrollToJobInput(using: proxy)
            focusedJobField = .link
        }

        appState.completeSecondJobRequest(request.id)
    }

    private func trackJobAddedIfNeeded() {
        guard hasJobInput, !didTrackJobAdded else { return }
        didTrackJobAdded = true
        appState.hasAddedJobThisSession = true
        AnalyticsService.shared.track(.jobAdded(
            hasURL: !viewModel.jobDescriptionURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            hasPaste: !viewModel.jobDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ))
    }

    private func openUploadPicker() {
        AnalyticsService.shared.track(.resumeUploadCTATapped(source: "home"))
        openResumeImporter()
    }

    private func openResumeImporter() {
        secondJobContext = nil
        isImporterFlowActive = true
        let held = viewModel.heldResume
        AnalyticsService.shared.track(.resumeFilePickerOpened(
            source: "home",
            fileType: held.fileType,
            sizeBucket: held.sizeBucket
        ))
        isImporterPresented = true
    }

    private func markImporterResolved() {
        isImporterFlowActive = false
    }

    /// Read at cancel time, not at open time: a cancel leaves the selection
    /// untouched, so this is what the user still has after backing out.
    private func trackPickerCancelled() {
        let held = viewModel.heldResume
        AnalyticsService.shared.track(.resumeFilePickerCancelled(
            source: "home",
            fileType: held.fileType,
            sizeBucket: held.sizeBucket
        ))
    }

    private func trackImporterCancellationIfNeeded() {
        guard isImporterFlowActive else { return }
        isImporterFlowActive = false
        trackPickerCancelled()
    }

    private func trackUploadCTASeenIfNeeded() {
        guard !didTrackUploadCTASeen else { return }
        didTrackUploadCTASeen = true
        AnalyticsService.shared.track(.resumeUploadCTASeen(source: "home"))
    }

    private func trackJobInputSeenIfNeeded() {
        guard !didTrackJobInputSeen else { return }
        didTrackJobInputSeen = true
        AnalyticsService.shared.track(.jobInputSeen(
            source: "home",
            mode: jobInputMode == .link ? "link" : "description"
        ))
    }

    private func runAnalysis() async {
        // `canOptimize`, not `isAuthenticated`: an anonymous session carries a
        // real auth.uid() and satisfies the pipeline's auth check and every RLS
        // policy, so a guest runs the same optimization a signed-in user does.
        // The free Match Check below is now only the fallback for a user with no
        // session at all — anonymous sign-in disabled, or offline at launch.
        if appState.canOptimize {
            if BackendConfig.isFitCheckEnabled {
                await prepareFitCheck()
            } else {
                await continueOptimization()
            }
        } else {
            await viewModel.runFreeATS(appState: appState)
            if viewModel.atsResult?.score?.overall != nil {
                let score = viewModel.atsResult?.score?.overall ?? 0
                let evaluation = JobInputPolicy.evaluate(
                    description: viewModel.jobDescription,
                    urlString: viewModel.jobDescriptionURL
                )
                AnalyticsService.shared.track(.freeATSCompleted(
                    scoreBucket: AnalyticsEvent.scoreBucket(for: score),
                    hasURL: evaluation.hasURLInput,
                    hasPaste: evaluation.hasDescriptionInput
                ))
                AnalyticsService.shared.track(.matchScoreViewed(
                    source: "own",
                    scoreBucket: AnalyticsEvent.scoreBucket(for: score)
                ))
            }
        }
    }

    private func trackAnalysisIntent() {
        let evaluation = JobInputPolicy.evaluate(
            description: viewModel.jobDescription,
            urlString: viewModel.jobDescriptionURL
        )
        // Track intent for anyone who can actually run the pipeline, guests
        // included — otherwise the funnel loses its top step for the very
        // population this change exists to serve.
        guard appState.canOptimize else { return }
        AnalyticsService.shared.track(.analysisCTATapped(
            source: "home",
            flowVersion: .current(isFitCheckEnabled: BackendConfig.isFitCheckEnabled),
            hasURL: evaluation.hasURLInput,
            hasPaste: evaluation.hasDescriptionInput
        ))
    }

    private func trackJobInputValidationIfNeeded() {
        let evaluation = jobInputEvaluation
        guard let reason = jobInputValidationTrackingPolicy.consume(evaluation.blockingReason) else { return }
        AnalyticsService.shared.track(.jobInputValidationShown(
            surface: "home",
            reason: reason,
            wordCountBucket: evaluation.wordCountBucket
        ))
    }

    private func prepareFitCheck() async {
        do {
            guard let upload = try await viewModel.ensureUploadedResumeForCurrentJob(appState: appState),
                  let resumeId = upload.resumeId,
                  !resumeId.isEmpty else {
                if viewModel.errorMessage == nil {
                    viewModel.errorMessage = NSLocalizedString("Upload did not return resume or job description ids.", comment: "")
                }
                return
            }

            fitCheckViewModel.resumeId = resumeId
            fitCheckViewModel.accessToken = appState.session?.accessToken
            fitCheckViewModel.jobDescription = viewModel.jobDescription
            fitCheckViewModel.jobDescriptionURL = viewModel.jobDescriptionURL
            fitCheckViewModel.resetToEntry()
            fitCheckViewModel.onOptimize = { _ in
                showFitCheck = false
                isCheckCancelled = false
                checkTask = Task { await continueOptimization() }
            }
            fitCheckViewModel.onSkip = { showFitCheck = false }
            fitCheckViewModel.onNeedResume = {
                showFitCheck = false
                openUploadPicker()
            }
            showFitCheck = true
        } catch where TailorViewModel.isCancellation(error) {
            return
        } catch let apiError as APIClientError {
            if viewModel.handleUnreadableJobLink(apiError) {
                // The message and the paste editor are set.
            } else if case .serverError(let status, _) = apiError, status == 400 {
                viewModel.errorMessage = JobInputPolicy.friendlyInputError()
            } else {
                viewModel.errorMessage = apiError.userFacingMessage
            }
            viewModel.isConnectionError = false
        } catch {
            viewModel.errorMessage = error.localizedDescription
            viewModel.isConnectionError = TailorViewModel.isConnectivityError(error)
        }
    }

    /// Applies every change in the review, then lands on the résumé.
    ///
    /// Same transition the Optimization Review screen used to drive — including
    /// carrying the fit floor forward (WP-45 D7), without which the next score
    /// could read lower than one already shown. Only the screen in the middle is
    /// gone: accepting at the fit check is the approval now.
    private func applyReviewAndLand(_ reviewId: String) async {
        // Belt and braces with the button's disabled state. The apply endpoint is
        // not idempotent — each call mints a new optimization — so a tap that
        // slips through while the first request is in flight silently creates a
        // second résumé and bills a second run. Three did, on device 2026-08-12.
        guard !isApplyingReview else { return }
        isApplyingReview = true
        defer { isApplyingReview = false }
        do {
            // Lines the résumé never says wait for the user: nothing is applied
            // until they choose on the "Add only if true" sheet (G2b).
            if case .applied(let result) = try await phraseConfirmation.start(reviewId: reviewId, backend: .service(appState)) {
                land(result, reviewId: reviewId)
            }
        } catch where TailorViewModel.isCancellation(error) {
            // Cancel on the check screen. Nothing was applied by this app; Home stays as it was.
            return
        } catch {
            viewModel.errorMessage = error.localizedDescription
            journeyRoute = nil
        }
    }

    /// Continue on the "Add only if true" sheet: every change plus the lines the user confirmed.
    private func applyConfirmedAndLand(_ pending: PendingPhraseConfirmation, confirmed: Set<String>) async {
        guard !isApplyingReview else { return }
        isApplyingReview = true
        defer { isApplyingReview = false }
        do {
            let result = try await phraseConfirmation.finish(pending, confirmed: confirmed, backend: .service(appState))
            land(result, reviewId: pending.reviewId)
        } catch {
            // The sheet stays up with the error and the user's choices: Continue retries
            // this review. Leaving it, or clearing the route, would force a new optimization.
            if phraseConfirmation.pending != nil { return }
            viewModel.errorMessage = error.localizedDescription
            journeyRoute = nil
        }
    }

    private func land(_ result: OptimizationAutoApplyService.Result, reviewId: String) {
        appState.rememberReviewId(reviewId, for: result.optimizationId)
        FirstSessionJourneyTransition.completeApply(
            optimizationId: result.optimizationId,
            persist: { optimizationId in
                FitBaselineStore.shared.carryForward(
                    from: viewModel.uploadResponse?.resumeId,
                    to: optimizationId,
                    currentJobKey: FitBaselineStore.jobKey(for: JobInputPolicy.evaluate(description: viewModel.jobDescription, urlString: viewModel.jobDescriptionURL, destination: .publicCheck))
                )
                FitBaselineStore.shared.carryForward(from: reviewId, to: optimizationId)
                appState.latestOptimizationId = optimizationId
                viewModel.recordAcceptedCheck(reviewId: reviewId, optimizationId: optimizationId)
                appState.rememberJobURL(viewModel.jobDescriptionURL, for: optimizationId)
                viewModel.pendingSaveResumeId = optimizationId
                journeyRoute = nil
            },
            showPreview: onShowOptimizedPreview
        )
    }

    private func continueOptimization() async {
        // optimizationStarted / optimizationCompleted are fired inside
        // TailorViewModel.optimize() — do not double-fire here.
        await viewModel.optimize(appState: appState)
        // Cancelled on the check screen: stay on Home, open nothing.
        guard !Task.isCancelled else { return }

        // Same résumé and job as a check the user already accepted: open that
        // résumé. Accepting the review again would mint a second optimization.
        if let reused = viewModel.reusedOptimizationId {
            appState.latestOptimizationId = reused
            onShowOptimizedPreview(reused)
            return
        }
        // The free check recorded its score against the resume id; every screen
        // from here on is keyed by the optimization. Join them, or the floor is
        // recorded and never found (WP-45 D7).
        FitBaselineStore.shared.carryForward(
            from: viewModel.uploadResponse?.resumeId,
            to: viewModel.optimizationId ?? viewModel.reviewId,
            currentJobKey: FitBaselineStore.jobKey(for: JobInputPolicy.evaluate(description: viewModel.jobDescription, urlString: viewModel.jobDescriptionURL, destination: .publicCheck))
        )

        let next = HomeJourneyNextStep.after(
            optimizationId: viewModel.optimizationId,
            reviewId: viewModel.reviewId,
            fit: viewModel.fitPreview
        )
        switch next {
        case .diagnosis(let optId):
            appState.latestOptimizationId = optId
            appState.rememberJobURL(viewModel.jobDescriptionURL, for: optId)
            viewModel.pendingSaveResumeId = optId
            diagnosisViewModel = ResumeDiagnosisViewModel(optimizationId: optId)
            journeyRoute = .diagnosis(optimizationId: optId)
        case .fitCheck(let reviewId):
            // The fit check comes first when the run measured one.
            //
            // This branch used to go straight to the accept screen, which is
            // why the fit check appeared to have been removed: the review-based
            // flow always returns a reviewId, so the diagnosis branch above was
            // effectively dead. The user sees where they stand and what
            // accepting would buy, then accepts.
            journeyRoute = .fitCheck(reviewId: reviewId)
        case .applyReview(let reviewId):
            // No fit preview, so there is no fit check to accept at — but
            // that must not put the Optimization Review screen back in the
            // way. #158 took it out of the happy path and this branch was
            // missed, so a run whose optimize call returned no fit (device,
            // 1.4.9 (22), 2026-08-12) still landed on it.
            //
            // It also skipped `rememberReviewId`, which is why the
            // before/after never appeared on Resume Diagnosis: the review
            // that explains the résumé was never associated with it. Both
            // symptoms, one branch. Held lines are still asked about: the
            // sheet is mounted on the stack, not on the fit check.
            //
            // Awaited, not a new Task: it stays part of the check Cancel stops,
            // and the check screen stays up from optimize to apply without a gap.
            await applyReviewAndLand(reviewId)
        case .stay:
            break
        }
    }

    // MARK: - Header & activation

    @ViewBuilder
    private var startContent: some View {
        if usesCompactAccessibilityStart {
            matchIntroduction
            uploadHero
            headerControls
            progressPath
            otherStarts
            returningResume
        } else if usesCompactStart {
            pageHeader
            returningResume
            uploadHero
            progressPath
                .opacity(appeared ? 1 : 0)
            otherStarts
        } else {
            pageHeader
            progressPath
                .opacity(appeared ? 1 : 0)
            returningResume
            uploadHero
            if !hasSelectedResume {
                otherStarts
            }
        }
    }

    private var pageHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerControls
            matchIntroduction
        }
    }

    @ViewBuilder
    private var headerControls: some View {
        if usesCompactAccessibilityStart {
            languageSwitcher
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        getStartedBadge
                        Spacer()
                        languageSwitcher
                    }

                    VStack(alignment: .leading, spacing: AppSpacing.sm) {
                        getStartedBadge
                        languageSwitcher
                    }
                }

                stepLabel
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppColors.textTertiary)
            }
        }
    }

    private var matchIntroduction: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("See how your résumé fits a job.")
                .font(.system(size: usesCompactAccessibilityStart ? compactTextSize : 20, weight: .bold, design: .rounded))
                .accessibilityAddTraits(.isHeader)
                .foregroundStyle(AppColors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Text("Your Match Score is an estimate.")
                .font(usesCompactAccessibilityStart ? .system(size: compactTextSize) : .subheadline)
                .foregroundStyle(AppColors.textSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var stepLabel: some View {
        switch currentStep {
        case 1: Text("Step 1 of 3")
        case 2: Text("Step 2 of 3")
        default: Text("Step 3 of 3")
        }
    }

    private var getStartedBadge: some View {
        Text("GET STARTED")
            .font(.caption2.weight(.black))
            .kerning(1.1)
            .foregroundStyle(AppColors.accentSky)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(AppColors.accentSky.opacity(0.12), in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(AppColors.accentSky.opacity(0.3), lineWidth: 1)
            )
            .fixedSize()
    }

    private var languageSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(LocalizationManager.AppLanguage.allCases) { language in
                languageButton(language)
            }
        }
        .padding(4)
        .background(AppColors.glassTint, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(AppColors.glassStroke, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Language")
    }

    private func languageButton(_ language: LocalizationManager.AppLanguage) -> some View {
        let isSelected = localization.language == language
        return Button {
            localization.setLanguage(language)
        } label: {
            Text(language.rawValue.uppercased())
                // The two-letter language code is a compact control label, not
                // reading content. Keep it stable while VoiceOver exposes the
                // fully localized language name at every Dynamic Type size.
                .font(.system(size: 14, weight: .black))
                .fixedSize()
                .frame(
                    minWidth: dynamicTypeSize.isAccessibilitySize ? 44 : 34,
                    minHeight: dynamicTypeSize.isAccessibilitySize ? 44 : 28
                )
                .foregroundStyle(isSelected ? Color.white : AppColors.textSecondary)
                .background(
                    isSelected ? AnyShapeStyle(AppGradients.cta) : AnyShapeStyle(Color.clear),
                    in: Capsule()
                )
                // Keep the compact pill visual, but give the control the full
                // 44pt minimum touch target at every Dynamic Type size.
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(language.displayName)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var progressPath: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: AppSpacing.sm) {
                    progressRow(index: 1, title: "Upload", isActive: viewModel.selectedResumeName?.isEmpty != false, isComplete: viewModel.selectedResumeName?.isEmpty == false)
                    progressRow(index: 2, title: "Add job", isActive: viewModel.selectedResumeName?.isEmpty == false && !hasJobInput, isComplete: hasJobInput)
                    progressRow(index: 3, title: "Match", isActive: hasJobInput, isComplete: hasCheckedThisMatch)
                }
            } else {
                HStack(spacing: AppSpacing.sm) {
                    progressChip(index: 1, title: "Upload", isActive: viewModel.selectedResumeName?.isEmpty != false, isComplete: viewModel.selectedResumeName?.isEmpty == false)
                    progressConnector(isComplete: viewModel.selectedResumeName?.isEmpty == false)
                    progressChip(index: 2, title: "Add job", isActive: viewModel.selectedResumeName?.isEmpty == false && !hasJobInput, isComplete: hasJobInput)
                    progressConnector(isComplete: hasJobInput)
                    progressChip(index: 3, title: "Match", isActive: hasJobInput, isComplete: hasCheckedThisMatch)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Progress path. Upload, add job, match.")
    }

    private func progressMarkerFill(isActive: Bool, isComplete: Bool) -> AnyShapeStyle {
        if isComplete { return AnyShapeStyle(AppGradients.primary) }
        if isActive { return AnyShapeStyle(AppGradients.cta) }
        return AnyShapeStyle(AppColors.glassTint)
    }

    private func progressRow(index: Int, title: LocalizedStringKey, isActive: Bool, isComplete: Bool) -> some View {
        HStack(spacing: AppSpacing.md) {
            ZStack {
                Circle()
                    .fill(progressMarkerFill(isActive: isActive, isComplete: isComplete))
                    .frame(width: 44, height: 44)
                if isComplete {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.black))
                        .foregroundStyle(.white)
                } else {
                    Text("\(index)")
                        .font(.body.weight(.black))
                        .foregroundStyle(isActive ? .white : AppColors.textTertiary)
                }
            }
            Text(title)
                .font(.body.weight(.bold))
                .foregroundStyle(isActive || isComplete ? AppColors.textPrimary : AppColors.textTertiary)
            Spacer()
        }
        .padding(AppSpacing.md)
        .background(
            isActive ? AppColors.accentSky.opacity(0.1) : AppColors.glassTint,
            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
        )
    }

    private func progressChip(index: Int, title: LocalizedStringKey, isActive: Bool, isComplete: Bool) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(progressMarkerFill(isActive: isActive, isComplete: isComplete))
                    .frame(width: 25, height: 25)

                if isComplete {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .black))
                        .foregroundStyle(.white)
                } else {
                    Text("\(index)")
                        .font(.caption.weight(.black))
                        .foregroundStyle(isActive ? .white : AppColors.textTertiary)
                }
            }

            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(isActive || isComplete ? AppColors.textPrimary : AppColors.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            (isActive ? AppColors.accentSky.opacity(0.1) : AppColors.glassTint),
            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(isActive ? AppColors.accentSky.opacity(0.34) : AppColors.glassStroke, lineWidth: 1)
        )
    }

    private func progressConnector(isComplete: Bool) -> some View {
        Rectangle()
            .fill(isComplete ? AppColors.accentSky.opacity(0.45) : Color.white.opacity(0.16))
            .frame(width: 12, height: 2)
    }

    private var uploadHero: some View {
        VStack(spacing: 0) {
            Button(action: openUploadPicker) {
                VStack(spacing: 0) {
                    uploadPanel
                    if !usesCompactStart {
                        uploadLocations
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                hasSelectedResume ? UploadCardCopy.selectedAccessibilityLabel : UploadCardCopy.uploadAccessibilityLabel
            )
            .onAppear(perform: trackUploadCTASeenIfNeeded)

            if usesCompactStart {
                sampleCVButton
            }

            if usesCompactAccessibilityStart {
                Text(UploadCardCopy.subtitle)
                    .font(.system(size: compactTextSize, weight: .medium))
                    .foregroundStyle(AppColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, AppSpacing.sm)
                    .accessibilityHidden(true)
            }
        }
        .padding(7)
        .background(AppColors.glassTint, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AppColors.glassStroke, lineWidth: 1)
        )
        .shadow(color: AppColors.accentSky.opacity(0.22), radius: 28, y: 12)
    }

    private var uploadPanel: some View {
        VStack(spacing: AppSpacing.md) {
            if !usesCompactAccessibilityStart {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(AppGradients.primary)
                        .frame(width: 58, height: 58)
                        .shadow(color: AppColors.accentSky.opacity(reduceMotion ? 0.32 : 0.55), radius: reduceMotion ? 14 : 22, y: 8)

                    Image(systemName: viewModel.selectedResumeName?.isEmpty == false ? "checkmark" : "square.and.arrow.up")
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(.white)
                }
            }

            VStack(spacing: 5) {
                Text(viewModel.selectedResumeName?.isEmpty == false ? "Résumé selected" : "Upload your résumé")
                    .font(usesCompactAccessibilityStart ? .system(size: compactTextSize, weight: .bold) : .title3.weight(.black))
                    .foregroundStyle(AppColors.textPrimary)

                if !usesCompactAccessibilityStart {
                    Group {
                        if let name = viewModel.selectedResumeName, !name.isEmpty {
                            Text(name)
                        } else {
                            Text(UploadCardCopy.subtitle)
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(hasSelectedResume ? AppColors.accentSky : AppColors.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
                }
            }

            HStack(spacing: AppSpacing.sm) {
                Image(systemName: "folder.fill")
                Text(viewModel.selectedResumeName?.isEmpty == false ? "Choose a different file" : "Choose a file")
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(usesCompactAccessibilityStart ? .system(size: compactTextSize) : .body)
            .fontWeight(.bold)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .frame(minHeight: 52)
            .foregroundStyle(.white)
            .background(AppGradients.cta, in: RoundedRectangle(cornerRadius: Theme.radiusButton, style: .continuous))
        }
        .padding(usesCompactStart ? 14 : 18)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [AppColors.accentSky.opacity(0.12), .clear],
                        center: .top,
                        startRadius: 0,
                        endRadius: 220
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                .foregroundStyle(AppColors.accentSky.opacity(0.42))
        )
    }

    private var uploadLocations: some View {
        HStack(spacing: AppSpacing.sm) {
            Image(systemName: "folder")
            Text("Files")
            Text("·").foregroundStyle(Color.white.opacity(0.25))
            Text("iCloud Drive")
            Text("·").foregroundStyle(Color.white.opacity(0.25))
            Text("Downloads")
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(AppColors.accentSky)
        .padding(.vertical, 12)
        .accessibilityHidden(true)
    }

    private var sampleCVButton: some View {
        Button { showSampleCV = true } label: {
            Label(SampleCVCopy.start, systemImage: "sparkles")
                .font(usesCompactAccessibilityStart ? .system(size: compactTextSize, weight: .bold) : .subheadline.weight(.bold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(usesCompactStart ? AppColors.accentSky : AppColors.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(Rectangle())
                .background {
                    if !usesCompactStart {
                        Color.clear.glassCard(cornerRadius: AppRadii.md)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.sampleCV")
    }

    private var otherStarts: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            if !usesCompactStart {
                sampleCVButton
            }

            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.xs) {
                Text(LinkedInHintCopy.hint)
                    .font(.footnote)
                    .foregroundStyle(AppColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button { showLinkedInHow = true } label: {
                    Text(LinkedInHintCopy.how)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(AppColors.accentSky)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.linkedinHow")
            }
        }
    }

    private var motivationStrip: some View {
        Label {
            Text("See what a recruiter notices in the first 7 seconds, then fix it.")
                .font(.footnote.weight(.medium))
                .foregroundStyle(AppColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "eye.fill")
                .foregroundStyle(AppColors.accentCyan)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColors.accentCyan.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AppColors.accentCyan.opacity(0.18), lineWidth: 1)
        )
    }

    private var activationBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(activationState.headline)
                .font(.headline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(activationState.subheadline)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.25), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var returningResume: some View {
        if !hasSelectedResume, activationState == .optimizedReady || activationState == .exportComplete {
            optimizedReadyCard
        }
    }

    private var optimizedReadyCard: some View {
        VStack(spacing: 12) {
            Button {
                onSwitchTab(.optimized)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.richtext.fill")
                        .foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("View optimized resume")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Preview and export your PDF")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(14)
                .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var privacyReassurance: some View {
        Label("Your resume is uploaded securely for analysis. Sign in only when you're ready to optimize and export.", systemImage: "lock.shield.fill")
            .font(.caption)
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Shared step UI

    private var libraryButton: some View {
        Button {
            if let token = appState.session?.accessToken {
                Task { await libraryViewModel.load(token: token) }
            }
            showLibraryPicker = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "books.vertical.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accentBlue)
                Text("Use a saved resume")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(12)
            .background(Theme.accentBlue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func stepCard(
        step: Int,
        title: LocalizedStringKey,
        subtitle: String,
        icon: String,
        isFilled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            let circleFill: AnyShapeStyle = isFilled ? AnyShapeStyle(Theme.brandGradient) : AnyShapeStyle(Theme.bgPrimary)
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(circleFill)
                        .frame(width: 36, height: 36)
                    if isFilled {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    } else {
                        Text("\(step)")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(verbatim: subtitle)
                        .font(.caption)
                        .foregroundStyle(isFilled ? Theme.accentBlue : Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: isFilled ? "pencil" : "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isFilled ? Theme.accentBlue : Theme.textTertiary)
            }
            .padding(16)
            .background(Theme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func stepConnector(filled: Bool) -> some View {
        HStack {
            Spacer().frame(width: 38)
            Rectangle()
                .fill(filled ? Theme.accent.opacity(0.5) : Theme.textTertiary.opacity(0.15))
                .frame(width: 2, height: 20)
                .padding(.leading, 17)
            Spacer()
        }
    }

    // MARK: - Job step

    private var jobInputCard: some View {
        let evaluation = jobInputEvaluation
        return VStack(alignment: .leading, spacing: 14) {
            if let secondJobContext {
                Label(secondJobContext, systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Which job is this for?")
                    .font(.title3.weight(.black))
                    .foregroundStyle(Theme.textPrimary)
                Group {
                    if jobInputMode == .link {
                        Text("A link from LinkedIn or the company site is enough.")
                    } else if viewModel.needsPastedJobDescription {
                        // Said here, above the box to use, not in the banner below the fold.
                        Text("We couldn't read that job link. Paste the job post here instead.")
                            .foregroundStyle(Color(hex: "FFD479"))
                    } else {
                        Text("Paste the full job post. The more of it, the better the match.")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            switch jobInputMode {
            case .link:
                // The card replaces the field only once the user has stopped
                // typing: a half-typed "linkedin.com" is already a valid link.
                if let url = evaluation.normalizedURL, focusedJobField != .link {
                    jobLinkCard(url)
                } else {
                    jobLinkField(evaluation)
                }
            case .description:
                jobDescriptionEditor(evaluation)
            }

            Button {
                switchJobInputMode(to: jobInputMode == .link ? .description : .link)
            } label: {
                Group {
                    if jobInputMode == .link {
                        Text("No link? Paste the job description")
                    } else {
                        Text("I have a job link")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppColors.accentSky)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(Theme.bgCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func jobLinkField(_ evaluation: JobInputPolicy.Evaluation) -> some View {
        let showsError = evaluation.blockingReason == .invalidURL && focusedJobField != .link
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "link")
                    .foregroundStyle(Theme.textTertiary)
                TextField("Paste the job link", text: $viewModel.jobDescriptionURL)
                    .focused($focusedJobField, equals: .link)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .foregroundStyle(Theme.textPrimary)
                    .tint(Theme.accent)
                    .accessibilityLabel(Text("Job Link"))
                if viewModel.jobDescriptionURL.isEmpty {
                    // The system button pastes without the "Allow Paste" prompt.
                    PasteButton(payloadType: String.self) { strings in
                        Task { @MainActor in useJobPaste(strings) }
                    }
                    .labelStyle(.titleOnly)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .tint(AppColors.accentSky)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 50)
            .background(Theme.bgPrimary.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        showsError ? Color.orange.opacity(0.7) : AppColors.accentSky.opacity(focusedJobField == .link ? 0.7 : 0.35),
                        lineWidth: 1.5
                    )
            )

            if showsError, let message = evaluation.validationMessage {
                Label(message, systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func jobLinkCard(_ url: String) -> some View {
        let host = URL(string: url)?.host()?.replacingOccurrences(of: "www.", with: "") ?? url
        return HStack(spacing: 12) {
            Image(systemName: "link")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(AppGradients.primary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: host)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(verbatim: url)
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Label("Job link added", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.green)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                viewModel.jobDescriptionURL = ""
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Remove job link"))
        }
        .padding(12)
        .background(Theme.bgPrimary.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.green.opacity(0.45), lineWidth: 1.5)
        )
    }

    private func jobDescriptionEditor(_ evaluation: JobInputPolicy.Evaluation) -> some View {
        let minimum = max(evaluation.minimumWordCount, 1)
        let isEnough = evaluation.wordCount >= minimum
        return VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.bgPrimary.opacity(0.55))
                if viewModel.jobDescription.isEmpty {
                    Text("Paste the job description here")
                        .foregroundStyle(Theme.textTertiary)
                        .font(.subheadline)
                        .padding(14)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $viewModel.jobDescription)
                    .focused($focusedJobField, equals: .description)
                    .scrollContentBackground(.hidden)
                    .background(.clear)
                    .padding(8)
                    .foregroundStyle(Theme.textPrimary)
                    .tint(Theme.accent)
                    .accessibilityLabel(Text("Paste the job description here"))
            }
            // Fixed height: a pasted post scrolls inside the box, so the word
            // meter and the way back to the link stay on screen.
            .frame(height: 170)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(AppColors.accentSky.opacity(focusedJobField == .description ? 0.7 : 0.35), lineWidth: 1.5)
            )

            ProgressView(value: min(Double(evaluation.wordCount) / Double(minimum), 1))
                .tint(isEnough ? Color.green : AppColors.accentSky)

            HStack {
                Group {
                    if isEnough {
                        Text("Enough to check")
                    } else {
                        Text("Paste a bit more of the description")
                    }
                }
                .foregroundStyle(isEnough ? Color.green : Theme.textSecondary)
                Spacer(minLength: 8)
                Text(isEnough
                    ? String(
                        format: NSLocalizedString("%lld words", comment: "Pasted job description word count, minimum met"),
                        evaluation.wordCount
                    )
                    : String(
                        format: NSLocalizedString("%lld of %lld words", comment: "Pasted job description: words so far, then the minimum"),
                        evaluation.wordCount,
                        evaluation.minimumWordCount
                    )
                )
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
            }
            .font(.caption.weight(.medium))
            .accessibilityElement(children: .combine)
        }
    }

    private func switchJobInputMode(to mode: JobInputMode) {
        // A link that never parsed cannot be sent, and once its field is
        // closed nobody could see or fix it.
        if mode == .description, !jobInputEvaluation.isURLValid {
            viewModel.jobDescriptionURL = ""
        }
        jobInputMode = mode
        focusedJobField = mode == .link ? .link : .description
    }

    /// One paste fills whichever input fits: a link (also pulled out of share
    /// text such as "Check out this job: https://…") goes to the link, a long
    /// post goes to the description.
    private func useJobPaste(_ strings: [String]) {
        guard let text = strings.first?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        let pasted = JobInputPolicy.evaluate(description: text, urlString: text)
        if let url = pasted.normalizedURL {
            viewModel.jobDescriptionURL = url
        }
        if pasted.normalizedURL == nil || pasted.wordCount >= Self.pastedPostWordThreshold {
            viewModel.jobDescription = text
        }
        jobInputMode = pasted.normalizedURL == nil ? .description : .link
        focusedJobField = nil
    }

    /// Share text around a link is a few words; a copied job post is far more.
    private static let pastedPostWordThreshold = 25

    #if DEBUG
    /// `--smoke-home-job` picks the résumé at `SMOKE_RESUME_PATH`, so the job step
    /// and the pinned check bar can be screenshotted without the file picker.
    /// Add `--smoke-job-url <link>` or `--smoke-job-words <n>` to fill the job.
    /// DEBUG only, like `--smoke-open-optimized-tab`; it ships in no Release build.
    private func applySmokeJobInputIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--smoke-home-job"),
              let path = ProcessInfo.processInfo.environment["SMOKE_RESUME_PATH"] else { return }
        viewModel.cachePickedFile(url: URL(fileURLWithPath: path), source: "smoke")
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        if let url = value(after: "--smoke-job-url") {
            viewModel.jobDescriptionURL = url
        }
        if let words = value(after: "--smoke-job-words").flatMap(Int.init) {
            viewModel.jobDescription = Array(repeating: "requirement", count: words).joined(separator: " ")
            jobInputMode = .description
        }
        // `--smoke-check-screen` opens the check screen with no network call, so it
        // can be screenshotted. Its stages run on time; Cancel closes it.
        if arguments.contains("--smoke-check-screen") {
            isSmokeCheckScreenShown = true
        }
    }

    /// `--smoke-sample-cv` and `--smoke-linkedin-how` open those sheets on
    /// Home so they can be screenshotted (add `--smoke-he` for Hebrew).
    private func applySmokeSheetsIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--smoke-he") { localization.setLanguage(.hebrew) }
        if arguments.contains("--smoke-en") { localization.setLanguage(.english) }
        if arguments.contains("--smoke-sample-cv") { showSampleCV = true }
        if arguments.contains("--smoke-linkedin-how") { showLinkedInHow = true }
    }
    #endif

    // MARK: - Check screen

    /// The check takes the whole screen (Story B). The apply that follows a check
    /// on Home keeps it up; an apply started from a pushed screen, or while the
    /// "Add only if true" sheet is up, shows its own progress there instead, and
    /// two modals cannot show at once.
    private var isCheckScreenShown: Bool {
        #if DEBUG
        if isSmokeCheckScreenShown { return true }
        #endif
        guard !isCheckCancelled else { return false }
        return viewModel.isOptimizing
            || viewModel.isRunningFreeATS
            || (isApplyingReview && journeyRoute == nil && phraseConfirmation.pending == nil)
    }

    /// "Save this resume?" for a run that just landed. A check that ends on Home
    /// sets `pendingSaveResumeId` while the check screen is still up, and iOS
    /// refuses a second presentation ("Attempt to present … which is already
    /// presenting", device log 2026-10-19), so the prompt was lost. It now waits
    /// for the check screen's `onDismiss`.
    private func presentSavePromptIfReady() {
        guard viewModel.pendingSaveResumeId != nil, !isCheckScreenShown, !isCheckScreenOnScreen else { return }
        guard RuntimeFeatures.isResumeLibraryEnabled else {
            viewModel.pendingSaveResumeId = nil
            return
        }
        saveDisplayName = viewModel.selectedResumeName ?? ""
        showSavePrompt = true
    }

    private var checkScreen: some View {
        let jobURL = JobInputPolicy.evaluate(
            description: viewModel.jobDescription,
            urlString: viewModel.jobDescriptionURL
        ).normalizedURL
        let upload: HomeCheckScreen.Upload
        if !viewModel.isOptimizing {
            upload = .untracked
        } else {
            upload = viewModel.isUploadingResume ? .inProgress : .finished
        }
        return HomeCheckScreen(
            resumeName: viewModel.selectedResumeName ?? "",
            job: HomeCheckJobLabel.from(normalizedURL: jobURL),
            upload: upload,
            onCancel: cancelCheck
        )
        // A full-screen cover does not inherit the app root's direction (the
        // Hebrew check rendered left-to-right on the simulator); same fix as Profile.
        .environment(\.layoutDirection, localization.layoutDirection)
    }

    /// Every check sends the résumé and job text to OpenAI, so the first one asks
    /// before the check screen opens. `APIClient` asks again at the send itself
    /// (`AIConsentGate`), which covers every other path; this earlier ask keeps
    /// the sheet from landing on top of the check screen. The center resumes
    /// only after the sheet has finished closing.
    private func startCheck() {
        guard checkStartLatch.begin() else { return }
        Task { @MainActor in
            defer { checkStartLatch.end() }
            guard await AIConsentCenter.shared.ensureConsent(source: "home_check") else { return }
            isCheckCancelled = false
            checkTask = Task { await runAnalysis() }
        }
    }

    /// Stops the check and returns to Home with the résumé and job as they were.
    /// A request the server already accepted may still finish there; the app no
    /// longer waits for it or shows its result.
    private func cancelCheck() {
        #if DEBUG
        isSmokeCheckScreenShown = false
        #endif
        isCheckCancelled = true
        checkTask?.cancel()
        checkTask = nil
    }

    // MARK: - Check bar

    /// True once a signed-in user still has the diagnosis they ran as a guest —
    /// the step in front of them is continuing from it, not producing it again.
    private var isContinuingFromGuestDiagnosis: Bool {
        appState.isAuthenticated && viewModel.postAuthStep == .continueToOptimize
    }

    private var checkButtonTitle: LocalizedStringKey {
        if isContinuingFromGuestDiagnosis { return "Continue to optimize" }
        return appState.canOptimize ? "Check my fit" : "Check my fit for free"
    }

    private var checkButtonIcon: String {
        if isContinuingFromGuestDiagnosis { return "arrow.forward.circle.fill" }
        return appState.canOptimize ? "wand.and.stars" : "gauge.medium"
    }

    private var isCheckRunning: Bool {
        viewModel.isOptimizing || viewModel.isRunningFreeATS || isApplyingReview
    }

    /// Pinned above the tab bar once a résumé is picked, so the next action is
    /// always on screen. Hidden while the no-session free result shows its own
    /// "Sign in to Optimize" button, so there is one primary action at a time.
    private var showsCheckBar: Bool {
        hasSelectedResume && !(viewModel.atsResult != nil && !appState.canOptimize)
    }

    private var checkBar: some View {
        let canRun = hasSelectedResume && hasJobInput
        let blockingMessage = canRun ? nil : jobInputEvaluation.validationMessage
        return VStack(spacing: 8) {
            Button {
                trackAnalysisIntent()
                startCheck()
            } label: {
                Group {
                    if isCheckRunning {
                        ProgressView().tint(.white)
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: checkButtonIcon)
                            Text(checkButtonTitle)
                                .fontWeight(.bold)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .foregroundStyle(canRun ? Color.white : Theme.textTertiary)
                .background(
                    canRun && !isCheckRunning
                        ? AnyShapeStyle(AppGradients.cta)
                        : AnyShapeStyle(Color.white.opacity(0.07)),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .disabled(!canRun || viewModel.isOptimizing || viewModel.isRunningFreeATS || checkStartLatch.isStarting)
            .accessibilityHint(blockingMessage.map { Text($0) } ?? Text(""))

            if let blockingMessage {
                Text(blockingMessage)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        // The floating tab bar's clearance does not reach this scroll view (the
        // content used to pad 100 by hand), so the bar clears it itself.
        .padding(.bottom, Theme.tabBarClearance - 12)
        .background {
            LinearGradient(
                stops: [
                    .init(color: Theme.bgPrimary.opacity(0), location: 0),
                    .init(color: Theme.bgPrimary.opacity(0.92), location: 0.3),
                    .init(color: Theme.bgPrimary, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private func errorBanner(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(.red)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

#Preview {
    HomeTabView(viewModel: TailorViewModel())
        .environment(AppState())
}
