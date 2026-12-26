import SwiftUI
import StoreKit
import UIKit

/// Size of the résumé card on the Optimized screen. It shows the top half of a
/// US Letter page (name, contact line, summary) so the score panel starts on
/// the first screen of a phone, above the pinned export bar.
nonisolated enum InlineResumePreviewLayout {
    /// US Letter, width over height.
    static let pageAspectRatio: CGFloat = 8.5 / 11
    /// Share of the page height the card shows.
    static let visiblePageFraction: CGFloat = 0.5
    /// Width over height of the card.
    static var cardAspectRatio: CGFloat { pageAspectRatio / visiblePageFraction }

    static func cardHeight(forWidth width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        return width / cardAspectRatio
    }
}

/// The optional steps between a tailored résumé and sending it. Users went
/// optimize, export, done, and never found the rest (tester, 2026-11-12: "you
/// built nice features, it's a pity people don't reach them").
nonisolated struct BeforeYouSendChecklist: Equatable {
    enum Step: CaseIterable, Equatable { case improveMatch, coverLetter, design }

    let hasImprovedMatch: Bool
    let hasCoverLetter: Bool
    let hasDesign: Bool

    func isDone(_ step: Step) -> Bool {
        switch step {
        case .improveMatch: return hasImprovedMatch
        case .coverLetter: return hasCoverLetter
        case .design: return hasDesign
        }
    }

    var isComplete: Bool { Step.allCases.allSatisfy(isDone) }
    /// The first step still open, in the order the steps are listed.
    var nextStep: Step? { Step.allCases.first { !isDone($0) } }
}

struct OptimizedResumeView: View {
    @Environment(AppState.self) private var appState
    @Environment(LocalizationManager.self) private var localization
    @Environment(\.requestReview) private var requestReview
    @Bindable var viewModel: OptimizedResumeViewModel
    var isActive = true
    var onSwitchTab: (ResumlyTab) -> Void = { _ in }
    /// The "Before you send" checklist. Only the Optimized tab sets it: other
    /// hosts (Profile, History) have no tabs to switch to.
    var showsNextSteps = false

    /// ATS headline percent for export "share score" copy (from Improve analysis).
    var atsScorePercent: Int? = nil

    @State private var showRefineSheet = false
    @State private var refineInstruction = ""
    @State private var editingSectionId: String? = nil
    @State private var isManualEditMode = false
    @State private var manualEditTextBySection: [String: String] = [:]
    @State private var manualEditError: String? = nil
    @State private var showDiscardManualEditConfirmation = false
    @State private var submitVM: SubmitApplicationViewModel? = nil
    @State private var showSubmitPackageSheet = false
    @State private var navigateToModifications = false

    // Download & copy
    @State private var isDownloadingPDF = false
    /// Set when the server answers 402 for this export; opens the paywall sheet.
    @State private var paywallOptimizationId: String?
    /// `match_score_viewed` once per screen, and only with this tab active.
    @State private var scoreViewPolicy = ScoreViewPolicy()
    /// The embedded preview failed to render; the paywall then opens without it.
    @State private var previewFailed = false
    @State private var pdfTempURL: URL? = nil
    /// Everything the last export produced, résumé first. Drives the share sheet.
    @State private var packageFileURLs: [URL] = []
    @State private var exportIncludedCoverLetter = false
    @State private var exportIncludedScreeningAnswers = false
    @State private var exportCoverLetterFailed = false
    @State private var showPDFShare = false
    @State private var shareOutcome: ShareOutcome?
    @State private var shareOptimizationId: String?
    @State private var pendingReviewOptimizationId: String? = nil
    @State private var showCopyConfirmation = false
    @State private var showExportSuccess = false
    @State private var navigateToDiagnosis = false
    @State private var previewActivationPolicy = PreviewActivationPolicy()

    // Target-reached celebration + save-account handoff (fires on a real
    // ATS score crossing the target band, never a fabricated value).
    @State private var showTargetReached = false
    @State private var showSaveAccount = false
    @State private var showSaveAccountOnboarding = false
    @State private var targetReachedPreviousScore: Int? = nil
    @State private var didShowTargetReached = false
    private let targetReachedThreshold = 80

    // Design VM for preview fidelity (passes current template + customization to preview)
    @State private var designVM: DesignViewModel? = nil
    // Updated by the preview web view after each render-preview call.
    // Passed to the export action so the PDF matches the displayed design template.
    @State private var renderedPreviewHTML: String? = nil
    /// The HTML the preview card is showing right now (also set on a cached
    /// render, which `renderedPreviewHTML` misses). The full-page sheet reads it.
    @State private var displayedPreviewHTML: String? = nil
    @State private var showFullResume = false

    var body: some View {
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                // The job this resume is aimed at. The scores themselves live in
                // exactly one place now (`atsInsightPanel`) — this header used to
                // carry its own Before/After pair, which is how the same screen
                // ended up showing three unlabelled numbers at once.
                if viewModel.jobTitle != nil {
                    targetRoleHeader
                        .padding(.top, AppSpacing.xl)
                        .padding(.horizontal, AppSpacing.lg)
                }

                // The resume is the primary deliverable. Keep it ahead of the
                // supporting ATS/diagnosis panels so opening this tab never looks
                // like the optimized document is missing on a phone-sized screen.
                if let optId = viewModel.optimizationIdentifier {
                    // Applied edits are reviewed here, before the page, so a
                    // user who never scrolls still finds them (tester, 2026-11-12).
                    if viewModel.hasVisibleAppliedChanges {
                        seeWhatChangedLink
                            .padding(.horizontal, AppSpacing.lg)
                    }

                    // A card showing the top of the page, not the whole page. A
                    // full page filled the phone, so users never learned the score
                    // and the next steps sit below it (tester, 2026-11-12). The
                    // page stays first (lesson 2026-07-14); the full page opens
                    // from the card.
                    ResumePreviewWebView(
                        optimizationId: optId,
                        sections: viewModel.sections,
                        contact: viewModel.contact,
                        templateId: designVM?.selectedTemplateId,
                        customization: designVM?.customization,
                        isActive: isActive,
                        isScrollEnabled: false,
                        renderedHTML: $renderedPreviewHTML,
                        onRenderFailed: {
                            previewFailed = true
                            displayedPreviewHTML = nil
                        },
                        onVisibleRender: { displayedHTML in
                            displayedPreviewHTML = displayedHTML
                            previewFailed = false
                            if let optimizationId = previewActivationPolicy.consumeVisibleRender(
                                optimizationId: viewModel.optimizationIdentifier,
                                renderedHTML: displayedHTML,
                                isActive: isActive
                            ) {
                                AnalyticsService.shared.track(
                                    .optimizedPreviewRendered(optimizationId: optimizationId)
                                )
                                AnalyticsService.shared.track(.pdfPreviewViewed(
                                    optimizationId: optimizationId,
                                    template: designVM?.selectedTemplateId ?? "default"
                                ))
                            }
                        }
                    )
                    .aspectRatio(InlineResumePreviewLayout.cardAspectRatio, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .bottom) { previewCardFooter }
                    .clipShape(RoundedRectangle(cornerRadius: AppRadii.lg))
                    .padding(.horizontal, AppSpacing.lg)
                    .accessibilityIdentifier("optimized-resume-preview")
                } else if viewModel.isLoadingSections || viewModel.isAwaitingInitialSections {
                    ProgressView("Loading resume…")
                        .tint(AppColors.accentViolet)
                        .padding(.top, AppSpacing.xl)
                }

                // One score panel. It carries the current number, the labelled
                // journey, the signals and the remaining blockers.
                if shouldShowATSInsightPanel {
                    atsInsightPanel
                        .padding(.horizontal, AppSpacing.lg)
                        .onAppear { recordScoreViewIfActive() }
                }

                if showsNextSteps, viewModel.optimizationIdentifier != nil {
                    beforeYouSendCard
                        .padding(.horizontal, AppSpacing.lg)
                }

                // Saving to My Resumes is secondary; it follows the score so the
                // score is what shows right under the page.
                if viewModel.optimizationIdentifier != nil {
                    savedResumePanel
                        .padding(.horizontal, AppSpacing.lg)
                }

                // Diagnosis used to sit in front of this screen as a checkpoint;
                // it is now reachable from it as an optional detail. Same screen,
                // same view model — only its position in the flow moved. With
                // applied changes the link sits above the page instead.
                if viewModel.optimizationIdentifier != nil, !viewModel.hasVisibleAppliedChanges {
                    seeWhatChangedLink
                        .padding(.horizontal, AppSpacing.lg)
                }

                // Improvement tools follow the primary preview and supporting evidence.
                if viewModel.optimizationIdentifier != nil {
                    improveActionsRow
                        .padding(.horizontal, AppSpacing.lg)
                        .padding(.top, viewModel.atsScoreBefore == nil && viewModel.atsScoreAfter == nil ? AppSpacing.xl : 0)
                }

                if let error = viewModel.errorMessage {
                    Text(error)
                        .font(.appCaption)
                        .foregroundStyle(.red)
                        .padding(.horizontal, AppSpacing.lg)
                }

                Spacer(minLength: 120)
            }
        }
        .scrollIndicators(.hidden)
        .task {
            if let optId = viewModel.optimizationIdentifier, designVM == nil {
                designVM = DesignViewModel(optimizationId: optId)
            }
            let currentDesignVM = designVM
            async let sectionLoad: Void = viewModel.loadSections(appState: appState)
            async let assignmentLoad: Void = currentDesignVM?.loadCurrentAssignment(token: appState.session?.accessToken) ?? ()
            await sectionLoad
            await assignmentLoad
            viewModel.restoreSavedResumeState(appState: appState)
            viewModel.restoreATSImprovementState(appState: appState)
        }
        .onChange(of: appState.resumePreviewRefreshToken) { _, _ in
            Task {
                await viewModel.forceReloadSections(appState: appState)
                await designVM?.loadCurrentAssignment(token: appState.session?.accessToken, forceRefresh: true)
            }
        }
        .onChange(of: viewModel.optimizationIdentifier) { _, newId in
            renderedPreviewHTML = nil
            displayedPreviewHTML = nil
            showFullResume = false
            pdfTempURL = nil
            showPDFShare = false
            shareOutcome = nil
            shareOptimizationId = nil
            showExportSuccess = appState.isExportComplete(for: newId)
            viewModel.restoreSavedResumeState(appState: appState)
            viewModel.restoreATSImprovementState(appState: appState)
            if let newId {
                designVM = DesignViewModel(optimizationId: newId)
                Task { await designVM?.loadCurrentAssignment(token: appState.session?.accessToken) }
            } else {
                designVM = nil
            }
        }
        .onChange(of: viewModel.atsScoreAfter) { oldValue, newValue in
            // A nil oldValue means this is the initial load (including viewing an
            // already-optimized resume from history), not a real improvement —
            // never treat that as a crossing, or re-opening a high-scoring resume
            // would fire a fake celebration.
            guard !didShowTargetReached,
                  let oldValue,
                  let newValue,
                  oldValue < targetReachedThreshold,
                  newValue >= targetReachedThreshold
            else { return }
            targetReachedPreviousScore = oldValue
            didShowTargetReached = true
            showTargetReached = true
        }
        .fullScreenCover(isPresented: $showTargetReached) {
            TargetReachedView(
                score: viewModel.atsScoreAfter ?? targetReachedThreshold,
                previousScore: targetReachedPreviousScore,
                onOpenDesign: {
                    showTargetReached = false
                    onSwitchTab(.design)
                },
                onSaveProgress: {
                    showTargetReached = false
                    showSaveAccount = true
                }
            )
        }
        .sheet(isPresented: $showSaveAccount) {
            SaveAccountSheetView(
                score: viewModel.atsScoreAfter ?? targetReachedThreshold,
                onContinueWithApple: {
                    showSaveAccount = false
                    showSaveAccountOnboarding = true
                },
                onMaybeLater: {
                    showSaveAccount = false
                }
            )
        }
        .sheet(isPresented: $showSaveAccountOnboarding) {
            NavigationStack {
                OnboardingView(viewModel: OnboardingViewModel(appState: appState))
            }
        }
        // A guest's résumé now stays open through sign-in, so this screen does too
        // and has to close the sheet itself.
        .onChange(of: appState.isAuthenticated) { _, isAuthenticated in
            if isAuthenticated { showSaveAccountOnboarding = false }
        }
        .exportPaywall(optimizationId: $paywallOptimizationId, entryPoint: "optimized") {
            // Credits granted: run the export the user tapped, no second tap.
            Task { await performExport() }
        }
        .screenBackground(showRadialGlow: false)
        .navigationTitle("Optimized Resume")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        navigateToModifications = true
                    } label: {
                        Label("Modification History", systemImage: "clock.arrow.circlepath")
                    }
                    .disabled(viewModel.optimizationIdentifier == nil)

                    Divider()

                    Button {
                        UIPasteboard.general.string = viewModel.plainTextResume
                        showCopyConfirmation = true
                    } label: {
                        Label("Copy Text", systemImage: "doc.on.doc")
                    }
                    .disabled(viewModel.sections.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(AppColors.textPrimary)
                }
            }
        }
        .onAppear {
            showExportSuccess = appState.isExportComplete(for: viewModel.optimizationIdentifier)
            trackOptimizedAndExportVisibilityIfNeeded()
        }
        .task(id: isActive) {
            guard isActive else { return }
            trackOptimizedAndExportVisibilityIfNeeded()
        }
        // Signing in on this screen changes the account; what is on screen
        // was seen by the new account too (second-model on #226).
        .onChange(of: appState.session?.userId) { _, _ in
            recordScoreViewIfActive()
            if renderedPreviewHTML != nil { appState.markPDFPreviewSeen() }
        }
        .onChange(of: isActive) { _, active in
            guard active else { return }
            trackOptimizedAndExportVisibilityIfNeeded()
            recordScoreViewIfActive()
        }
        .onChange(of: viewModel.optimizationIdentifier) { _, _ in
            trackOptimizedAndExportVisibilityIfNeeded()
        }
        .task(id: "\(viewModel.optimizationIdentifier ?? "none"):\(isActive)") {
            trackSavePromptVisibilityIfNeeded()
        }
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
        .sheet(isPresented: $showFullResume) {
            fullResumeSheet
        }
        .sheet(isPresented: $showRefineSheet) {
            refineSheet
        }
        .sheet(isPresented: $showSubmitPackageSheet) {
            if let submitVM {
                SubmitApplicationSheet(
                    vm: submitVM,
                    accessToken: appState.session?.accessToken
                )
            }
        }
        .sheet(isPresented: $isManualEditMode) {
            manualEditSheet
        }
        .sheet(isPresented: $showPDFShare, onDismiss: handlePDFShareDismissed) {
            if !packageFileURLs.isEmpty, let id = shareOptimizationId {
                ShareSheet(items: packageFileURLs) { outcome in
                    guard shareOptimizationId == id else { return }
                    shareOutcome = outcome
                    AnalyticsService.shared.track(.exportShareResult(optimizationId: id, outcome: outcome.rawValue))
                }
                    .ignoresSafeArea()
            }
        }
        .overlay(alignment: .top) {
            if showCopyConfirmation {
                Label("Copied to clipboard", systemImage: "checkmark.circle.fill")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, AppSpacing.lg)
                    .padding(.vertical, AppSpacing.sm)
                    .background(AppColors.accentTeal, in: Capsule())
                    .padding(.top, AppSpacing.md)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            withAnimation { showCopyConfirmation = false }
                        }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: showCopyConfirmation)
        .navigationDestination(isPresented: $navigateToModifications) {
            if let optId = viewModel.optimizationIdentifier {
                ModificationHistoryView(
                    viewModel: ModificationHistoryViewModel(optimizationId: optId)
                )
            } else {
                Text("Optimization not available.")
                    .foregroundStyle(AppColors.textSecondary)
            }
        }
        // A run that would lower the score is a question, not a result.
        //
        // Nothing has been written at this point: the server scores the
        // candidate résumé before persisting precisely so that declining costs
        // the user nothing. That matters because résumé content has no revert —
        // once an expert pass rewrites it there is no way back, which is why
        // this decision happens before the rewrite lands rather than after.
        .alert(
            "Keep your current score?",
            isPresented: Binding(
                get: { viewModel.pendingScoreDecrease != nil },
                set: { if !$0 { viewModel.discardPendingScoreDecrease() } }
            ),
            presenting: viewModel.pendingScoreDecrease
        ) { pending in
            Button("Keep \(pending.keptPercent)%", role: .cancel) {
                viewModel.discardPendingScoreDecrease()
            }
            Button("Apply anyway", role: .destructive) {
                Task { await viewModel.acceptPendingScoreDecrease(token: appState.session?.accessToken, appState: appState) }
            }
        } message: { pending in
            Text(
                "This change would take your match score from \(pending.keptPercent)% to \(pending.measuredPercent)%. Nothing has been changed yet."
            )
        }
        .navigationDestination(isPresented: $navigateToDiagnosis) {
            if let optId = viewModel.optimizationIdentifier {
                // Reached from "See what changed": the only way on is back to
                // the résumé, so say that (tester, 2026-11-12, was unsure the
                // top arrow would return her).
                ResumeDiagnosisView(
                    viewModel: ResumeDiagnosisViewModel(optimizationId: optId),
                    onImprove: { navigateToDiagnosis = false },
                    onEditTargetJob: { navigateToDiagnosis = false },
                    returnActionTitle: "Back to my résumé"
                )
            } else {
                Text("Optimization not available.")
                    .foregroundStyle(AppColors.textSecondary)
            }
        }
    }

    // MARK: - See what changed

    /// Opens the before/after diagnosis for this optimization.
    ///
    /// Deliberately a link, not a step. As a checkpoint in front of the résumé
    /// it reached 5 people while 80 applied an optimization, so it was already
    /// not being seen — and it was the only route onward to this screen, which
    /// is what stranded the other 71.
    private var seeWhatChangedLink: some View {
        Button {
            guard let optId = viewModel.optimizationIdentifier else { return }
            AnalyticsService.shared.track(.whatChangedTapped(optimizationId: optId))
            navigateToDiagnosis = true
        } label: {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: "arrow.left.arrow.right.circle")
                    .imageScale(.medium)
                    .foregroundStyle(AppColors.accentTeal)
                VStack(alignment: .leading, spacing: 2) {
                    Text("See what changed")
                        .font(.appSubheadline.weight(.semibold))
                        .foregroundStyle(AppColors.textPrimary)
                    Text("Your résumé before and after, side by side")
                        .font(.appCaption)
                        .foregroundStyle(AppColors.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .imageScale(.small)
                    .foregroundStyle(AppColors.textSecondary)
            }
            .padding(AppSpacing.lg)
            .glassCard(cornerRadius: AppRadii.lg)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("see-what-changed")
    }

    // MARK: - Before you send

    private var checklist: BeforeYouSendChecklist {
        BeforeYouSendChecklist(
            hasImprovedMatch: viewModel.hasCompletedATSImprovement,
            hasCoverLetter: appState.submitPackageRecord(for: viewModel.optimizationIdentifier)?.hasCoverLetter == true,
            hasDesign: designVM?.selectedTemplateId != nil
        )
    }

    private var beforeYouSendCard: some View {
        let list = checklist
        return VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Before you send")
                .font(.appSubheadline.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)
            Text(list.isComplete ? "All set. Export below." : "Optional steps that make the application stronger.")
                .font(.appCaption)
                .foregroundStyle(AppColors.textSecondary)

            ForEach(BeforeYouSendChecklist.Step.allCases, id: \.self) { step in
                checklistRow(step, done: list.isDone(step), isNext: list.nextStep == step)
            }
        }
        .padding(AppSpacing.lg)
        .glassCard(cornerRadius: AppRadii.lg)
        .accessibilityIdentifier("before-you-send")
    }

    private func checklistRow(_ step: BeforeYouSendChecklist.Step, done: Bool, isNext: Bool) -> some View {
        let title: LocalizedStringKey
        switch step {
        case .improveMatch: title = "Improve match"
        case .coverLetter: title = "Add a cover letter"
        case .design: title = "Choose a design"
        }
        return Button {
            switch step {
            case .improveMatch:
                AnalyticsService.shared.track(.atsImproveTapped(currentScore: viewModel.currentATSScore))
                Task { await viewModel.improveATS(token: appState.session?.accessToken, appState: appState) }
            case .coverLetter:
                onSwitchTab(.expert)
            case .design:
                onSwitchTab(.design)
            }
        } label: {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? AppColors.accentTeal : (isNext ? AppColors.accentViolet : AppColors.textTertiary))
                Text(title)
                    .font(.appSubheadline.weight(isNext ? .semibold : .regular))
                    .foregroundStyle(done ? AppColors.textSecondary : AppColors.textPrimary)
                    .strikethrough(done, color: AppColors.textTertiary)
                Spacer(minLength: 0)
                if !done {
                    Image(systemName: "chevron.forward")
                        .imageScale(.small)
                        .foregroundStyle(AppColors.textTertiary)
                }
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(done || (step == .improveMatch && viewModel.isImprovingATS))
        .accessibilityAddTraits(done ? .isSelected : [])
    }

    // MARK: - Preview card

    /// Fade and "View full resume" over the bottom of the card. Shown only once
    /// a page is on screen, so the loading and "Try Again" states stay tappable.
    @ViewBuilder
    private var previewCardFooter: some View {
        if displayedPreviewHTML != nil {
            ZStack(alignment: .bottom) {
                // The whole card opens the full page. It also sits above the web
                // view, so a swipe on the card scrolls this screen.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { showFullResume = true }
                    .accessibilityHidden(true)

                LinearGradient(
                    colors: [Color.white.opacity(0), Color.white.opacity(0.95)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 88)
                .allowsHitTesting(false)

                Button {
                    showFullResume = true
                } label: {
                    Label("View full resume", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.appSubheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, AppSpacing.lg)
                        .padding(.vertical, AppSpacing.sm)
                        .background(Capsule().fill(AppColors.accentViolet))
                }
                .buttonStyle(.plain)
                .padding(.bottom, AppSpacing.md)
                .accessibilityIdentifier("view-full-resume")
            }
        }
    }

    private var fullResumeSheet: some View {
        NavigationStack {
            Group {
                if let html = displayedPreviewHTML {
                    RenderedResumeHTMLView(html: html)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    ProgressView()
                        .tint(AppColors.accentViolet)
                }
            }
            .navigationTitle("Optimized Resume")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showFullResume = false }
                }
            }
        }
        // A sheet does not inherit the app's right-to-left direction (lesson
        // 2026-10-19); only the résumé HTML carries its own.
        .environment(\.layoutDirection, localization.layoutDirection)
    }

    // MARK: - ATS score card (unchanged)

    private var shouldShowATSInsightPanel: Bool {
        viewModel.optimizationIdentifier != nil
            && (viewModel.atsScoreBefore != nil || viewModel.atsScoreAfter != nil || !viewModel.atsBlockers.isEmpty)
    }

    /// Just the target role. No scores — they live in `atsInsightPanel` only.
    private var targetRoleHeader: some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            if let title = viewModel.jobTitle {
                HStack(spacing: AppSpacing.xs) {
                    Image(systemName: "briefcase.fill")
                        .imageScale(.small)
                        .foregroundStyle(AppColors.accentTeal)
                    Text(title.decodingHTMLEntities())
                        .font(.appSubheadline)
                        .foregroundStyle(AppColors.textPrimary)
                    if let co = viewModel.company {
                        Text("· \(co.decodingHTMLEntities())")
                            .font(.appSubheadline)
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
            }
            Text("Tailored for this role.")
                .font(.appCaption)
                .foregroundStyle(AppColors.textTertiary)
        }
        .padding(AppSpacing.lg)
        .glassCard(cornerRadius: AppRadii.lg)
    }

    /// Plain-language label for the headline number, so "85" is never an
    /// unattributed figure floating next to two other unattributed figures.
    private var currentScoreCaption: LocalizedStringKey {
        "Current score for the resume shown above"
    }

    private var atsInsightPanel: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text("Estimated Match Score")
                        .font(.appCaption.weight(.bold))
                        .foregroundStyle(AppColors.accentTeal)
                    Text(currentScoreCaption)
                        .font(.appSubheadline.weight(.semibold))
                        .foregroundStyle(AppColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(viewModel.atsStatusDescription)
                        .font(.appCaption)
                        .foregroundStyle(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let previousBest = viewModel.previousBestLabel {
                        Text(previousBest)
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(AppColors.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: AppSpacing.sm)

                VStack(spacing: 2) {
                    Text("\(viewModel.currentATSScore)")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundStyle(atsStatusColor)
                    Text("/ 100")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(AppColors.textTertiary)
                }
                .frame(minWidth: 88)
                .padding(.vertical, AppSpacing.sm)
                .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: AppRadii.md, style: .continuous))
            }

            if let explanation = viewModel.atsLowScoreExplanation {
                Label(explanation, systemImage: "exclamationmark.triangle.fill")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(AppColors.accentSky)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(AppSpacing.md)
                    .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: AppRadii.md, style: .continuous))
            }

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Score signals")
                    .font(.appCaption.weight(.bold))
                    .foregroundStyle(AppColors.textTertiary)
                ForEach(viewModel.atsInsightRows) { row in
                    atsInsightRow(row)
                }
            }

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Top blockers")
                    .font(.appCaption.weight(.bold))
                    .foregroundStyle(AppColors.textTertiary)
                ForEach(Array(viewModel.atsRecommendedActions.prefix(3).enumerated()), id: \.offset) { _, action in
                    HStack(alignment: .top, spacing: AppSpacing.sm) {
                        Circle()
                            .fill(AppColors.accentTeal)
                            .frame(width: 7, height: 7)
                            .padding(.top, 6)
                        Text(action)
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(AppColors.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if !viewModel.keywordSuggestions.isEmpty {
                addableKeywordsSection
            }

            if viewModel.hasCompletedATSImprovement {
                Label(
                    viewModel.atsUpliftMessage ?? "Done. Your score is updated.",
                    systemImage: "checkmark.seal.fill"
                )
                .font(.appCaption.weight(.semibold))
                .foregroundStyle(AppColors.accentTeal)
                .fixedSize(horizontal: false, vertical: true)
                .padding(AppSpacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: AppRadii.md, style: .continuous))
                .accessibilityIdentifier("fit-improvement-complete")
            } else {
                // Same name as the blocker tip above ("Run Improve match…"), so
                // the tip and the button read as one thing (tester, 2026-11-12:
                // "Improve fit once" did not say what it does).
                Button {
                    AnalyticsService.shared.track(.atsImproveTapped(currentScore: viewModel.currentATSScore))
                    Task { await viewModel.improveATS(token: appState.session?.accessToken, appState: appState) }
                } label: {
                    HStack(spacing: AppSpacing.sm) {
                        if viewModel.isImprovingATS {
                            ProgressView()
                                .tint(AppColors.textPrimary)
                        } else {
                            Image(systemName: "gauge.with.dots.needle.67percent")
                        }
                        Text(viewModel.isImprovingATS ? "Improving match…" : "Improve match")
                    }
                    .font(.appSubheadline.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(GradientButtonStyle())
                .disabled(viewModel.isImprovingATS)
                .accessibilityIdentifier("improve-fit-once")

                Text("A second pass on keywords and metrics.")
                    .font(.appCaption)
                    .foregroundStyle(AppColors.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(AppSpacing.lg)
        .glassCard(cornerRadius: AppRadii.lg)
    }

    private func atsInsightRow(_ row: ATSInsightRow) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack {
                Text(row.title)
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)
                Spacer()
                Text("\(row.score)")
                    .font(.appCaption.weight(.bold))
                    .foregroundStyle(atsSignalColor(score: row.score))
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AppColors.glassStroke)
                    Capsule()
                        .fill(atsSignalColor(score: row.score))
                        .frame(width: proxy.size.width * CGFloat(row.score) / 100)
                }
            }
            .frame(height: 8)

            Text(row.reason)
                .font(.appCaption)
                .foregroundStyle(AppColors.textTertiary)
        }
        .padding(.vertical, 2)
    }

    private var addableKeywordsSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Addable keywords")
                .font(.appCaption.weight(.bold))
                .foregroundStyle(AppColors.textTertiary)
            Text("These appear in the job description but not your resume. Review the proposed wording before adding it.")
                .font(.appCaption)
                .foregroundStyle(AppColors.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(viewModel.keywordSuggestions) { blocker in
                keywordSuggestionRow(blocker)
            }
        }
    }

    private func keywordSuggestionRow(_ blocker: ATSOptimizationBlocker) -> some View {
        let suggestionId = blocker.id
        let isApproved = viewModel.keywordsApproved.contains(suggestionId)
        let isPreviewing = viewModel.keywordsBeingPreviewed.contains(suggestionId)
        let isApproving = viewModel.keywordsBeingApproved.contains(suggestionId)
        let preview = viewModel.keywordPreviews[suggestionId]
        let error = viewModel.keywordPreviewErrors[suggestionId]

        return VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack(alignment: .top, spacing: AppSpacing.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(blocker.title.decodingHTMLEntities())
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(AppColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    // The old guard was exact equality, so a detail differing
                    // only in whitespace or case rendered as a duplicate line
                    // directly under the title (seen on device 2026-07-29).
                    if let detail = blocker.detail?.decodingHTMLEntities(),
                       !detail.isEquivalentCopy(to: blocker.title.decodingHTMLEntities()) {
                        Text(detail)
                            .font(.appCaption)
                            .foregroundStyle(AppColors.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: AppSpacing.sm)

                if isApproved {
                    Label("Added", systemImage: "checkmark.circle.fill")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(AppColors.accentTeal)
                } else if preview == nil {
                    Button {
                        Task { await viewModel.previewKeyword(suggestionId: suggestionId, token: appState.session?.accessToken) }
                    } label: {
                        if isPreviewing {
                            ProgressView()
                        } else {
                            Text("Preview")
                                .font(.appCaption.weight(.semibold))
                        }
                    }
                    .disabled(isPreviewing)
                }
            }

            if let preview, !isApproved {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    ForEach(Array(preview.enumerated()), id: \.offset) { _, field in
                        if let newValue = field.newValue {
                            Text(describeAffectedFieldChange(field, newValue: newValue))
                                .font(.appCaption)
                                .foregroundStyle(AppColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    HStack(spacing: AppSpacing.sm) {
                        Button {
                            Task { await viewModel.approveKeyword(suggestionId: suggestionId, token: appState.session?.accessToken) }
                        } label: {
                            if isApproving {
                                ProgressView()
                            } else {
                                Text("Approve")
                                    .font(.appCaption.weight(.bold))
                            }
                        }
                        .disabled(isApproving)
                        .buttonStyle(GradientButtonStyle())

                        Button("Reject") {
                            viewModel.rejectKeyword(suggestionId: suggestionId)
                        }
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(AppColors.textTertiary)
                    }
                }
                .padding(.top, AppSpacing.xs)
            }

            if let error {
                Text(error)
                    .font(.appCaption)
                    .foregroundStyle(AppColors.accentSky)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, AppSpacing.xs)
    }

    private func describeAffectedFieldChange(_ field: ChatAffectedField, newValue: JSONValue) -> String {
        "Proposed: \(newValue.displayString)"
    }

    // MARK: - New bottom bar

    private var bottomBar: some View {
        VStack(spacing: AppSpacing.sm) {
            if showExportSuccess || appState.isExportComplete(for: viewModel.optimizationIdentifier) {
                exportSuccessActions
            }

            GradientButton(
                title: exportButtonTitle,
                icon: "arrow.down.doc.fill",
                isLoading: isDownloadingPDF
            ) {
                Task { await performExport() }
            }
            .disabled(viewModel.optimizationIdentifier == nil || isDownloadingPDF)

            // What this export will carry, stated before the tap rather than after it.
            Text(pendingPackageSummary)
                .font(.appCaption)
                .foregroundStyle(AppColors.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                openSubmitPackage()
            } label: {
                Label("Save this application to Me", systemImage: "tray.and.arrow.down.fill")
                    .font(.appSubheadline.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .glassCard(cornerRadius: AppRadii.md)
            }
            .buttonStyle(GradientButtonStyle())
            .disabled(viewModel.optimizationIdentifier == nil || viewModel.sections.isEmpty)
        }
        .padding(AppSpacing.lg)
        .background(.ultraThinMaterial.opacity(0.8))
    }

    private var savedResumePanel: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            switch viewModel.savedResumeState {
            case .idle:
                Text("Keep this optimized resume in Saved Resumes so you can reuse it later.")
                    .font(.appCaption)
                    .foregroundStyle(AppColors.textTertiary)
                Button {
                    Task { await viewModel.saveOptimizedResume(appState: appState) }
                } label: {
                    Label("Save to My Resumes", systemImage: "bookmark.fill")
                        .font(.appSubheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .glassCard(cornerRadius: AppRadii.md)
                }
                .buttonStyle(GradientButtonStyle())
                .disabled(!viewModel.hasVisibleAppliedChanges)
            case .saving:
                HStack(spacing: AppSpacing.sm) {
                    ProgressView().tint(AppColors.accentViolet)
                    Text("Saving resume…")
                        .font(.appSubheadline.weight(.semibold))
                }
            case .saved(let resume):
                Label(resume.displayName ?? resume.filename, systemImage: "checkmark.circle.fill")
                    .font(.appSubheadline.weight(.semibold))
                    .foregroundStyle(AppColors.accentTeal)
                Text("Saved in My Resumes")
                    .font(.appCaption)
                    .foregroundStyle(AppColors.textTertiary)
            case .failed(let message):
                Text(message)
                    .font(.appCaption)
                    .foregroundStyle(.red)
                Button("Try Save Again") {
                    Task { await viewModel.saveOptimizedResume(appState: appState) }
                }
                .font(.appSubheadline.weight(.semibold))
            }
        }
        .padding(AppSpacing.lg)
        .glassCard(cornerRadius: AppRadii.lg)
    }

    private var improveActionsRow: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Improve further")
                .font(.appCaption.weight(.semibold))
                .foregroundStyle(AppColors.textTertiary)
                .padding(.leading, AppSpacing.xs)

            HStack(spacing: AppSpacing.md) {
                improveButton(title: "Refine", icon: "wand.and.stars") {
                    editingSectionId = heuristicSectionId
                    refineInstruction = ""
                    showRefineSheet = true
                }
                .disabled(viewModel.sections.isEmpty || viewModel.optimizationIdentifier == nil)

                improveButton(title: isManualEditMode ? "Done" : "Edit", icon: isManualEditMode ? "checkmark.circle" : "square.and.pencil") {
                    openManualEditor()
                }
                .disabled(viewModel.sections.isEmpty || viewModel.optimizationIdentifier == nil || viewModel.isSaving)

                improveButton(title: "Design", icon: "paintbrush") {
                    onSwitchTab(.design)
                }
                .disabled(viewModel.optimizationIdentifier == nil)

                improveButton(title: ResumlyTab.expert.label, icon: "rectangle.stack.badge.person.crop") {
                    onSwitchTab(.expert)
                }
                .disabled(viewModel.optimizationIdentifier == nil)
            }
        }
    }

    private func improveButton(title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.appCaption.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .glassCard(cornerRadius: AppRadii.md)
        }
        .buttonStyle(GradientButtonStyle())
    }

    private var atsStatusColor: Color {
        switch viewModel.atsStatusLabel {
        case "High": return AppColors.accentTeal
        case "Strong": return AppColors.accentSky
        case "Medium": return AppColors.accentCyan
        default: return AppColors.accentViolet
        }
    }

    private func atsSignalColor(score: Int) -> Color {
        if score >= 80 { return AppColors.accentTeal }
        if score >= 70 { return AppColors.accentSky }
        if score >= 55 { return AppColors.accentCyan }
        return AppColors.accentViolet
    }

    private var manualEditSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                manualSectionSelector

                if let section = selectedManualSection {
                    focusedManualEditor(section)
                } else {
                    ContentUnavailableView("No section selected", systemImage: "doc.text")
                        .foregroundStyle(AppColors.textSecondary)
                }

                if let manualEditError {
                    Text(manualEditError)
                        .font(.appCaption)
                        .foregroundStyle(.red)
                }

                Spacer(minLength: 0)
            }
            .padding(AppSpacing.lg)
            .screenBackground(showRadialGlow: false)
            .navigationTitle("Edit Resume")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(selectedManualSection.map(hasPendingManualEdit(for:)) ?? false)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        closeManualEditorRespectingDirtyState()
                    }
                    .foregroundStyle(AppColors.textSecondary)
                }
            }
            .confirmationDialog(
                "Discard unsaved edit?",
                isPresented: $showDiscardManualEditConfirmation,
                titleVisibility: .visible
            ) {
                Button("Discard", role: .destructive) {
                    if let section = selectedManualSection {
                        manualEditTextBySection[section.id] = section.body
                    }
                    isManualEditMode = false
                }
                Button("Keep Editing", role: .cancel) {}
            }
        }
    }

    private var manualSectionSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppSpacing.sm) {
                ForEach(viewModel.sections) { section in
                    Button {
                        editingSectionId = section.id
                        manualEditError = nil
                    } label: {
                        Text(section.type.displayName)
                            .font(.appCaption.weight(.semibold))
                            .foregroundStyle(editingSectionId == section.id ? .black : AppColors.textPrimary)
                            .padding(.horizontal, AppSpacing.md)
                            .frame(height: 36)
                            .background(
                                editingSectionId == section.id ? AppColors.accentTeal : .clear,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(AppColors.glassStroke, lineWidth: editingSectionId == section.id ? 0 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func focusedManualEditor(_ section: OptimizedResumeSection) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: 4) {
                Text(section.type.displayName)
                    .font(.appHeadline)
                    .foregroundStyle(AppColors.textPrimary)
                Text("Edit only facts you can verify. Save refreshes the preview and Match Score.")
                    .font(.appCaption)
                    .foregroundStyle(AppColors.textTertiary)
            }

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: AppRadii.md, style: .continuous)
                    .fill(.black.opacity(0.18))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppRadii.md, style: .continuous)
                            .strokeBorder(AppColors.glassStroke, lineWidth: 1)
                    )

                TextEditor(text: manualEditBinding(for: section))
                    .font(.appBody)
                    .foregroundStyle(AppColors.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(AppSpacing.sm)
                    .frame(minHeight: max(220, editorHeight(for: section.body)))
            }

            HStack(spacing: AppSpacing.sm) {
                Button {
                    manualEditTextBySection[section.id] = section.body
                    manualEditError = nil
                } label: {
                    Label("Cancel", systemImage: "xmark")
                        .font(.appCaption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .glassCard(cornerRadius: AppRadii.md)
                }
                .buttonStyle(GradientButtonStyle())
                .disabled(viewModel.isSaving || !hasPendingManualEdit(for: section))

                Button {
                    Task { await saveManualEdit(section) }
                } label: {
                    Label(viewModel.isSaving ? "Saving" : "Save", systemImage: "checkmark")
                        .font(.appCaption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .glassCard(cornerRadius: AppRadii.md)
                }
                .buttonStyle(GradientButtonStyle())
                .disabled(viewModel.isSaving || !hasPendingManualEdit(for: section))
            }
        }
    }

    private var selectedManualSection: OptimizedResumeSection? {
        if let editingSectionId,
           let selected = viewModel.sections.first(where: { $0.id == editingSectionId }) {
            return selected
        }
        return viewModel.sections.first
    }

    private func manualEditBinding(for section: OptimizedResumeSection) -> Binding<String> {
        Binding(
            get: { manualEditTextBySection[section.id] ?? section.body },
            set: { manualEditTextBySection[section.id] = $0 }
        )
    }

    private func editorHeight(for text: String) -> CGFloat {
        let lineCount = max(4, min(12, text.components(separatedBy: .newlines).count + 2))
        return CGFloat(lineCount * 24)
    }

    private func hasPendingManualEdit(for section: OptimizedResumeSection) -> Bool {
        let current = manualEditTextBySection[section.id] ?? section.body
        return current != section.body
    }

    private func openManualEditor() {
        manualEditTextBySection = Dictionary(uniqueKeysWithValues: viewModel.sections.map { ($0.id, $0.body) })
        editingSectionId = heuristicSectionId ?? viewModel.sections.first?.id
        manualEditError = nil
        isManualEditMode = true
    }

    private func closeManualEditorRespectingDirtyState() {
        if let section = selectedManualSection, hasPendingManualEdit(for: section) {
            showDiscardManualEditConfirmation = true
        } else {
            isManualEditMode = false
        }
    }

    @MainActor
    private func saveManualEdit(_ section: OptimizedResumeSection) async {
        let text = manualEditTextBySection[section.id] ?? section.body
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            manualEditError = "Section text cannot be empty."
            return
        }
        manualEditError = nil
        await viewModel.saveManualEdit(sectionId: section.id, newText: text, token: appState.session?.accessToken)
        guard viewModel.errorMessage == nil else { return }
        manualEditTextBySection[section.id] = text
        renderedPreviewHTML = nil
        await viewModel.rescanATS(token: appState.session?.accessToken)
    }

    private func openSubmitPackage() {
        submitVM = SubmitApplicationViewModel(
            resumeProvider: viewModel,
            storedArtifacts: appState.submitPackageRecord(for: viewModel.optimizationIdentifier)
        )
        showSubmitPackageSheet = true
    }

    /// Names the artifacts this optimization actually has, so Export never promises
    /// something the share sheet will not contain.
    /// "Package" only when there is more than the résumé to package (tester,
    /// 2026-11-12: "why application package?" when exporting a résumé alone).
    private var exportButtonTitle: LocalizedStringKey {
        let record = appState.submitPackageRecord(for: viewModel.optimizationIdentifier)
        let hasExtras = record?.hasCoverLetter == true || record?.hasScreeningAnswers == true
        return hasExtras ? "Export application package" : "Export résumé"
    }

    private var pendingPackageSummary: LocalizedStringKey {
        let record = appState.submitPackageRecord(for: viewModel.optimizationIdentifier)
        switch (record?.hasCoverLetter == true, record?.hasScreeningAnswers == true) {
        case (true, true):
            return "Includes your résumé, cover letter, and screening answers."
        case (true, false):
            return "Includes your résumé and cover letter."
        case (false, true):
            return "Includes your résumé and screening answers."
        case (false, false):
            return "Résumé only. Write a cover letter in Expert to include one."
        }
    }

    private var exportSuccessHeadline: LocalizedStringKey {
        if let shareOutcome {
            switch shareOutcome {
            case .completed: return "Shared via selected activity"
            case .cancelled: return "Sharing cancelled. File ready."
            case .failed: return "Sharing failed. File ready to retry."
            }
        }
        switch (exportIncludedCoverLetter, exportIncludedScreeningAnswers) {
        case (true, true):
            return "Files ready: résumé, cover letter, screening answers"
        case (true, false):
            return "Files ready: résumé and cover letter"
        case (false, true):
            return "Files ready: résumé and screening answers"
        case (false, false):
            return "File ready: résumé"
        }
    }

    /// Only when there is genuinely no letter to attach. This state is also restored on
    /// relaunch from the persisted export flag, where the in-memory result flags are all
    /// false — without the record check it would tell a user who already has a cover
    /// letter that they have none.
    private var shouldOfferCoverLetterAfterExport: Bool {
        !exportIncludedCoverLetter
            && appState.submitPackageRecord(for: viewModel.optimizationIdentifier)?.hasCoverLetter != true
    }

    private var exportSuccessActions: some View {
        VStack(spacing: AppSpacing.sm) {
            Label(exportSuccessHeadline, systemImage: "checkmark.circle.fill")
                .font(.appSubheadline.weight(.semibold))
                .foregroundStyle(AppColors.accentTeal)
                .frame(maxWidth: .infinity, alignment: .leading)

            // What shipped, and what did not. The founder's device walk exported after
            // running the cover-letter mode and had no way to tell the letter was
            // missing until they opened the files.
            if exportCoverLetterFailed {
                Text("Your cover letter could not be attached this time. The résumé file is ready.")
                    .font(.appCaption)
                    .foregroundStyle(AppColors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if shouldOfferCoverLetterAfterExport {
                Button {
                    onSwitchTab(.expert)
                } label: {
                    Label("No cover letter yet — write one in Expert", systemImage: "arrow.right.circle")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(AppColors.accentTeal)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: AppSpacing.md) {
                Button {
                    Task { await performExport() }
                } label: {
                    Label("Share again", systemImage: "square.and.arrow.up")
                        .font(.appCaption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .glassCard(cornerRadius: AppRadii.md)
                }
                .buttonStyle(GradientButtonStyle())

                Button {
                    guard let optimizationId = viewModel.optimizationIdentifier else { return }
                    appState.requestSecondJob(from: optimizationId)
                    AnalyticsService.shared.track(.secondJobStarted)
                    onSwitchTab(.tailor)
                } label: {
                    Label("Optimize for another job", systemImage: "plus.circle")
                        .font(.appCaption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .glassCard(cornerRadius: AppRadii.md)
                }
                .buttonStyle(GradientButtonStyle())
            }
        }
    }

    @MainActor
    private func performExport() async {
        guard !isDownloadingPDF,
              let optimizationId = viewModel.optimizationIdentifier else { return }
        AnalyticsService.shared.track(.exportPdfTapped(optimizationId: optimizationId))
        isDownloadingPDF = true
        viewModel.errorMessage = nil
        defer { isDownloadingPDF = false }
        if designVM == nil {
            designVM = DesignViewModel(optimizationId: optimizationId)
        }
        // Read before the design load: a rejected token refresh there signs out,
        // and that must stop the export, not turn it into a guest one.
        let beganSignedIn = appState.session != nil
        // The saved design loads in the background. Read it after that load, not before.
        let settings = await designVM?.exportDesignSettings(token: appState.session?.accessToken) {
            await appState.refreshAccessToken()
        } ?? nil
        let sections = viewModel.sections
        let contact = viewModel.contact
        // No settings means the saved design could not be read. Do not fetch a
        // styled page for the default template as if it were the user's choice;
        // use the loaded preview or the server PDF instead.
        var loadStyledHTML: (@MainActor () async throws -> String?)?
        if let settings {
            loadStyledHTML = { [appState] in
                try await appState.callWithFreshToken { token in
                    try await StyledResumeHTML.fetch(
                        optimizationId: optimizationId,
                        templateId: settings.templateId,
                        customization: settings.customization,
                        sections: sections,
                        contact: contact,
                        token: token,
                        service: RuntimeServices.resumeDesignService()
                    )
                }
            }
        }
        do {
            let result = try await ResumeExportAction.exportPDF(
                viewModel: viewModel,
                appState: appState,
                renderedHTML: renderedPreviewHTML,
                loadStyledHTML: loadStyledHTML,
                beganSignedIn: beganSignedIn
            )
            pdfTempURL = result.fileURL
            packageFileURLs = result.packageFileURLs
            exportIncludedCoverLetter = result.includedCoverLetter
            exportIncludedScreeningAnswers = result.includedScreeningAnswers
            exportCoverLetterFailed = result.coverLetterFailed
            shareOutcome = nil
            shareOptimizationId = result.optimizationId
            pendingReviewOptimizationId = result.optimizationId
            showPDFShare = true
            showExportSuccess = true
        } catch ExportCreditsError.creditsRequired {
            openPaywallIfEligible(optimizationId)
        } catch APIClientError.paymentRequired {
            openPaywallIfEligible(optimizationId)
        } catch ExportCreditsError.accountRequired {
            // Exports need a real account once the gate is on (spec 6.3).
            showSaveAccount = true
        } catch {
            if case .serverError(_, let message)? = error as? APIClientError {
                viewModel.errorMessage = message
            } else {
                viewModel.errorMessage = String(format: NSLocalizedString("PDF export failed: %@", comment: ""), error.localizedDescription)
            }
        }
    }

    /// The paywall opens only after this account saw its own score and the
    /// preview (plan 3.1). With no score on this screen the rule cannot be met
    /// here, so the paywall opens rather than leaving the 402 with no way on.
    @MainActor
    private func openPaywallIfEligible(_ optimizationId: String) {
        let eligibility = appState.paywallEligibility(
            requiresScore: shouldShowATSInsightPanel,
            requiresPreview: !previewFailed
        )
        if let notice = eligibility.notice {
            viewModel.errorMessage = notice
        } else {
            paywallOptimizationId = optimizationId
        }
    }

    /// Called when the panel appears and when the tab becomes active, because
    /// a panel mounted in the hidden tab has no second `onAppear`.
    private func recordScoreViewIfActive() {
        let outcome = scoreViewPolicy.consume(
            panelShown: shouldShowATSInsightPanel,
            isActive: isActive,
            score: viewModel.atsScoreAfter ?? viewModel.atsScoreBefore
        )
        if outcome.markSeen { appState.markMatchScoreSeen() }
        if let score = outcome.trackedScore {
            AnalyticsService.shared.track(.matchScoreViewed(
                source: "own",
                scoreBucket: AnalyticsEvent.scoreBucket(for: score)
            ))
        }
    }

    @MainActor
    private func handlePDFShareDismissed() {
        pdfTempURL = nil
        packageFileURLs = []
        defer { pendingReviewOptimizationId = nil }

        guard let optimizationId = pendingReviewOptimizationId,
              appState.isExportComplete(for: optimizationId)
        else {
            return
        }

        let gate = ReviewPromptGate()
        guard gate.claimAfterSuccessfulExport(hasCompletedExport: true) else { return }

        AnalyticsService.shared.track(.appStoreReviewRequested(source: "export_success"))
        requestReview()
    }

    // Impressions are claimed from `ImpressionLog`, not from view-local state.
    // A `@State` Set is only as long-lived as the view, and two views for two
    // different optimizations were briefly alive at once during the tab swap —
    // which sent `optimized_viewed` and `export_cta_seen` twice, the second copy
    // carrying the previous optimization's id (device, 1.4.9, 2026-08-12).
    private func trackOptimizedAndExportVisibilityIfNeeded() {
        guard isActive, let optimizationId = viewModel.optimizationIdentifier else { return }
        trackImpression(.optimizedViewed(optimizationId: optimizationId), id: optimizationId)
        trackImpression(.exportCTASeen(optimizationId: optimizationId), id: optimizationId)
    }

    private func trackSavePromptVisibilityIfNeeded() {
        guard isActive, let optimizationId = viewModel.optimizationIdentifier else { return }
        trackImpression(.savedResumePromptViewed(optimizationId: optimizationId), id: optimizationId)
    }

    /// Sends an impression at most once per optimization, per app process.
    ///
    /// Keyed off the event's own wire name so the guard cannot drift from the
    /// event it protects.
    private func trackImpression(_ event: AnalyticsEvent, id: String) {
        guard ImpressionLog.shared.claim(event.name, id: id) else { return }
        AnalyticsService.shared.track(event)
    }

    // MARK: - Refine sheet

    /// Picks the best target section for a whole-resume refine.
    private var heuristicSectionId: String? {
        viewModel.sections.first(where: { $0.type == .summary })?.id
            ?? viewModel.sections.first(where: { $0.type == .experience })?.id
            ?? viewModel.sections.first?.id
    }

    @ViewBuilder
    private var refineSheet: some View {
        NavigationStack {
            VStack(spacing: AppSpacing.xl) {
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    Text("Refinement Instruction")
                        .font(.appSubheadline)
                        .foregroundStyle(AppColors.textPrimary)

                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: AppRadii.lg, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .overlay(
                                RoundedRectangle(cornerRadius: AppRadii.lg, style: .continuous)
                                    .strokeBorder(AppColors.glassStroke, lineWidth: 1)
                            )

                        if refineInstruction.isEmpty {
                            Text("e.g. Make it more concise and add leadership examples…")
                                .font(.appBody)
                                .foregroundStyle(AppColors.textTertiary)
                                .padding(AppSpacing.lg)
                                .allowsHitTesting(false)
                        }

                        TextEditor(text: $refineInstruction)
                            .font(.appBody)
                            .foregroundStyle(AppColors.textPrimary)
                            .scrollContentBackground(.hidden)
                            .padding(AppSpacing.md)
                            .frame(minHeight: 120)
                    }
                }

                if let pending = viewModel.pendingRefine {
                    BulletDiffRow(
                        original: pending.original,
                        optimized: pending.suggested,
                        onAccept: {
                            Task {
                                if let sid = editingSectionId {
                                    await viewModel.acceptRefine(sectionId: sid, acceptedText: pending.suggested, token: appState.session?.accessToken)
                                    showRefineSheet = false
                                }
                            }
                        },
                        onReject: {
                            viewModel.rejectRefine()
                        }
                    )
                }

                if viewModel.pendingRefine == nil {
                    GradientButton(
                        title: "Refine Resume",
                        icon: "wand.and.stars",
                        isLoading: viewModel.isRefining
                    ) {
                        Task {
                            if let sid = editingSectionId {
                                await viewModel.refineSection(sectionId: sid, instruction: refineInstruction, token: appState.session?.accessToken)
                            }
                        }
                    }
                }

                Spacer()
            }
            .padding(AppSpacing.lg)
            .screenBackground(showRadialGlow: false)
            .navigationTitle("Refine Resume")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        viewModel.rejectRefine()
                        showRefineSheet = false
                    }
                    .foregroundStyle(AppColors.textSecondary)
                }
            }
        }
    }
}

private struct SubmitApplicationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Bindable var vm: SubmitApplicationViewModel
    let accessToken: String?

    @State private var showCopiedCoverLetter = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    if let package = vm.package {
                        packageView(package)
                    } else {
                        formView
                    }

                    if let error = vm.errorMessage {
                        Text(error)
                            .font(.appCaption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(AppSpacing.lg)
            }
            .screenBackground(showRadialGlow: false)
            .navigationTitle("Submit Package")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(AppColors.textSecondary)
                }
            }
            .overlay(alignment: .top) {
                if showCopiedCoverLetter {
                    Label("Cover letter copied", systemImage: "checkmark.circle.fill")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, AppSpacing.lg)
                        .padding(.vertical, AppSpacing.sm)
                        .background(AppColors.accentTeal, in: Capsule())
                        .padding(.top, AppSpacing.md)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                withAnimation { showCopiedCoverLetter = false }
                            }
                        }
                }
            }
        }
    }

    private var formView: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            internalPackageNotice

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Role")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(AppColors.textTertiary)
                TextField("Job title", text: $vm.jobTitle)
                    .textInputAutocapitalization(.words)
                    .submitPackageField()
            }

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Company")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(AppColors.textTertiary)
                TextField("Company name", text: $vm.companyName)
                    .textInputAutocapitalization(.words)
                    .submitPackageField()
            }

            if let missingContextMessage = vm.missingContextMessage {
                Label(missingContextMessage, systemImage: "info.circle.fill")
                    .font(.appCaption)
                    .foregroundStyle(AppColors.textSecondary)
                    .padding(AppSpacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: AppRadii.md, style: .continuous))
            }

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Job Link")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(AppColors.textTertiary)
                TextField("LinkedIn or job post URL", text: $vm.sourceURLString)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitPackageField()
            }

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Cover Letter Notes")
                    .font(.appCaption.weight(.semibold))
                    .foregroundStyle(AppColors.textTertiary)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: AppRadii.md, style: .continuous)
                        .fill(.black.opacity(0.18))
                        .overlay(
                            RoundedRectangle(cornerRadius: AppRadii.md, style: .continuous)
                                .strokeBorder(AppColors.glassStroke, lineWidth: 1)
                        )
                    if vm.coverLetterContext.isEmpty {
                        Text("Optional details to mention")
                            .font(.appBody)
                            .foregroundStyle(AppColors.textTertiary)
                            .padding(AppSpacing.lg)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $vm.coverLetterContext)
                        .font(.appBody)
                        .foregroundStyle(AppColors.textPrimary)
                        .scrollContentBackground(.hidden)
                        .padding(AppSpacing.md)
                        .frame(minHeight: 110)
                }
            }

            GradientButton(
                title: "Create Package",
                icon: "paperplane.fill",
                isLoading: vm.isSubmitting
            ) {
                Task {
                    await vm.submit(token: accessToken)
                    // Anything this run generated becomes durable immediately, so the
                    // next Export attaches it without waiting for a save to Me.
                    if let package = vm.package {
                        appState.rememberExpertArtifacts(
                            for: package.optimizationId,
                            coverLetterText: package.coverLetterText,
                            coverLetterRunId: package.coverLetterRunId,
                            coverLetterSelectionIndex: package.coverLetterSelectionIndex,
                            screeningAnswers: package.screeningAnswers.map {
                                SubmitPackageCachedScreeningAnswer(
                                    id: $0.id,
                                    question: $0.question,
                                    answer: $0.answer,
                                    evidenceUsed: $0.evidenceUsed,
                                    confidenceNote: $0.confidenceNote
                                )
                            },
                            screeningRunId: package.screeningRunId
                        )
                    }
                }
            }
            .disabled(!vm.canSubmit)
        }
    }

    private func packageView(_ package: SubmitApplicationPackage) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            Label(
                package.application == nil ? "Package ready" : "Saved to Me",
                systemImage: package.application == nil ? "tray.full.fill" : "checkmark.circle.fill"
            )
                .font(.appHeadline)
                .foregroundStyle(AppColors.accentTeal)

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(package.application?.jobTitle ?? package.jobTitle)
                    .font(.appSubheadline.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)
                Text(package.application?.companyName ?? package.companyName)
                    .font(.appCaption)
                    .foregroundStyle(AppColors.textTertiary)
            }
            .padding(AppSpacing.lg)
            .glassCard(cornerRadius: AppRadii.lg)

            if package.application == nil {
                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    Text("This is an internal tracking package. Saving it adds it to Me; it does not send anything to the recruiter.")
                        .font(.appCaption)
                        .foregroundStyle(AppColors.textSecondary)

                    GradientButton(
                        title: "Save Package to Me",
                        icon: "tray.and.arrow.down.fill",
                        isLoading: vm.isSavingPackage
                    ) {
                        Task {
                            await vm.savePackageToMe(token: accessToken)
                            if let savedPackage = vm.package, savedPackage.application != nil {
                                appState.rememberSubmitPackage(
                                    for: savedPackage.optimizationId,
                                    sourceURLString: savedPackage.sourceURLString,
                                    coverLetterText: savedPackage.coverLetterText,
                                    screeningAnswers: savedPackage.screeningAnswers.map {
                                        SubmitPackageCachedScreeningAnswer(
                                            id: $0.id,
                                            question: $0.question,
                                            answer: $0.answer,
                                            evidenceUsed: $0.evidenceUsed,
                                            confidenceNote: $0.confidenceNote
                                        )
                                    }
                                )
                                appState.applicationsRefreshToken += 1
                            }
                        }
                    }
                    .disabled(vm.isSavingPackage)
                }
            } else {
                Label("Saved internally in Me. Nothing was sent automatically; you can share the resume, copy the cover letter, or open the job link when you are ready.", systemImage: "person.crop.circle.badge.checkmark")
                    .font(.appCaption)
                    .foregroundStyle(AppColors.textSecondary)
            }

            packageAssetsView(package)

            VStack(spacing: AppSpacing.sm) {
                ShareLink(item: package.resumePDFURL) {
                    Label("Share Resume PDF", systemImage: "square.and.arrow.up")
                        .font(.appSubheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .glassCard(cornerRadius: AppRadii.md)
                }
                .buttonStyle(GradientButtonStyle())

                Button {
                    UIPasteboard.general.string = package.coverLetterText
                    withAnimation { showCopiedCoverLetter = true }
                } label: {
                    Label("Copy Cover Letter", systemImage: "doc.on.doc")
                        .font(.appSubheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .glassCard(cornerRadius: AppRadii.md)
                }
                .buttonStyle(GradientButtonStyle())

                if let url = package.jobURL {
                    Button {
                        UIApplication.shared.open(url)
                    } label: {
                        Label("Submit at Job Link", systemImage: "safari")
                            .font(.appSubheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .glassCard(cornerRadius: AppRadii.md)
                    }
                    .buttonStyle(GradientButtonStyle())
                }
            }

            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Cover Letter")
                    .font(.appSubheadline.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)
                Text(package.coverLetterText)
                    .font(.appBody)
                    .foregroundStyle(AppColors.textSecondary)
                    .textSelection(.enabled)
            }
            .padding(AppSpacing.lg)
            .glassCard(cornerRadius: AppRadii.lg)

            if !package.screeningAnswers.isEmpty {
                screeningAnswersView(package.screeningAnswers)
            }
        }
    }

    private var internalPackageNotice: some View {
        Label(
            "Internal package only. Nothing is sent to a recruiter from here. Use this to save, share, and track your application.",
            systemImage: "lock.shield.fill"
        )
        .font(.appCaption)
        .foregroundStyle(AppColors.textSecondary)
        .padding(AppSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: AppRadii.md, style: .continuous))
    }

    private func packageAssetsView(_ package: SubmitApplicationPackage) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Package Contents")
                .font(.appSubheadline.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)

            Label("Resume PDF", systemImage: "doc.fill")
                .font(.appCaption)
                .foregroundStyle(AppColors.textSecondary)

            Label("Cover Letter", systemImage: "doc.text.fill")
                .font(.appCaption)
                .foregroundStyle(AppColors.textSecondary)

            if let url = package.jobURL {
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Label("Job Link", systemImage: "link")
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(AppColors.textSecondary)
                    Text(package.sourceURLString ?? url.absoluteString)
                        .font(.appCaption)
                        .foregroundStyle(AppColors.textPrimary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
            } else {
                Label("No job link is attached yet. Add the job URL before saving so the package can track this application.", systemImage: "exclamationmark.triangle.fill")
                    .font(.appCaption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(AppSpacing.lg)
        .glassCard(cornerRadius: AppRadii.lg)
    }

    private func screeningAnswersView(_ answers: [ExpertScreeningAnswer]) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("Screening Answers")
                .font(.appSubheadline.weight(.semibold))
                .foregroundStyle(AppColors.textPrimary)

            ForEach(answers) { answer in
                VStack(alignment: .leading, spacing: AppSpacing.xs) {
                    Text(answer.question)
                        .font(.appCaption.weight(.semibold))
                        .foregroundStyle(AppColors.textSecondary)
                    Text(answer.answer)
                        .font(.appBody)
                        .foregroundStyle(AppColors.textPrimary)
                        .textSelection(.enabled)
                    if let note = answer.confidenceNote {
                        Text(note)
                            .font(.appCaption)
                            .foregroundStyle(AppColors.textTertiary)
                    }
                }
            }
        }
        .padding(AppSpacing.lg)
        .glassCard(cornerRadius: AppRadii.lg)
    }
}

private extension View {
    func submitPackageField() -> some View {
        self
            .font(.appBody)
            .foregroundStyle(AppColors.textPrimary)
            .padding(.horizontal, AppSpacing.lg)
            .frame(minHeight: 48)
            .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: AppRadii.md, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppRadii.md, style: .continuous)
                    .strokeBorder(AppColors.glassStroke, lineWidth: 1)
            )
    }
}

#Preview {
    NavigationStack {
        OptimizedResumeView(
            viewModel: OptimizedResumeViewModel(
                optimizationId: "mock-opt-001",
                sections: [
                    OptimizedResumeSection(id: "s1", type: .summary, body: "Experienced engineer specializing in TypeScript and cloud infrastructure.", status: "optimized"),
                    OptimizedResumeSection(id: "s2", type: .experience, body: "Led migration of legacy system, cutting costs by 30%.", status: "improved"),
                ],
                optimizationService: MockResumeOptimizationService()
            )
        )
    }
    .environment(AppState())
    .environment(LocalizationManager.shared)
}
