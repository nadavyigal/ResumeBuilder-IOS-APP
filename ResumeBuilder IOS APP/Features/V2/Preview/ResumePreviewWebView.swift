import SwiftUI
import StoreKit
import WebKit
import OSLog

private let previewLogger = Logger(subsystem: "ResumeBuilder", category: "ResumePreview")

struct ResumePreviewWebView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.requestReview) private var requestReview
    let optimizationId: String
    let sections: [OptimizedResumeSection]
    var contact: ResumeContact? = nil
    var templateId: String? = nil
    var customization: DesignCustomization? = nil
    var isActive = true
    /// Off when the preview sits inside another scroll view as a card, so a
    /// swipe on it scrolls the screen instead of the page.
    var isScrollEnabled = true
    var renderDebounce: Duration = .zero
    /// Optional binding — when provided, updated each time the rendered HTML changes.
    /// The parent can read this to generate a PDF that matches the displayed design.
    var renderedHTML: Binding<String?> = .constant(nil)
    /// The preview could not be shown; the caller then lets the paywall open
    /// without it, since the server PDF can still be bought.
    var onRenderFailed: @MainActor () -> Void = {}
    /// Fires only after WKWebView confirms the HTML navigation finished, carrying the
    /// markup that was actually displayed so the caller can judge what the user saw.
    var onVisibleRender: @MainActor (String) -> Void = { _ in }

    @State private var html: String?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var pdfURL: URL?
    @State private var showSharePDF = false
    /// Set only after a validated PDF reaches the share sheet; the review
    /// request waits for that sheet to close (same contract as the Improve screen).
    @State private var pendingReviewAfterShare = false
    @State private var isDownloadingPDF = false
    /// Set when the server answers 402 for this export; opens the paywall sheet.
    @State private var paywallOptimizationId: String?
    /// Set when the server answers 401 `account_required`: exports need a real account.
    @State private var showAccountOnboarding = false
    @State private var previewPolicy = PreviewRequestPolicy()
    @State private var downloadError: String?

    private let designService: any ResumeDesignServiceProtocol = RuntimeServices.resumeDesignService()
    private var previewRequestKey: String {
        let localeKey = LocalizationManager.shared.language.rawValue
        let sectionKey = sections
            .map { "\($0.id):\($0.type.rawValue):\($0.status):\($0.body)" }
            .joined(separator: "|")
        let customizationKey = customization.map { "\($0.spacing):\($0.accentColor):\($0.fontStyle)" } ?? "default"
        let contactKey = contact.map { "\($0.name ?? ""):\($0.email ?? ""):\($0.phone ?? ""):\($0.location ?? ""):\($0.linkedin ?? "")" } ?? "no-contact"
        return "\(optimizationId)|\(templateId ?? "ats-clean")|\(customizationKey)|\(contactKey)|\(sectionKey.hashValue)|\(localeKey)"
    }

    var body: some View {
        Group {
            if isLoading {
                VStack(spacing: AppSpacing.lg) {
                    ProgressView()
                        .tint(AppColors.accentViolet)
                    Text("Rendering preview…")
                        .font(.appCaption)
                        .foregroundStyle(AppColors.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let html {
                WebKitHTMLView(
                    html: html,
                    baseURL: BackendConfig.apiBaseURL,
                    isScrollEnabled: isScrollEnabled,
                    onLoadSuccess: {
                        appState.markPDFPreviewSeen()
                        onVisibleRender(html)
                    }
                ) { message in
                    previewLogger.error("Preview WebKit load failed for optimization \(optimizationId, privacy: .public): \(message, privacy: .public)")
                    errorMessage = NSLocalizedString("Preview unavailable. Try downloading the PDF instead.", comment: "")
                    self.html = nil
                }
                    .ignoresSafeArea(edges: .bottom)
            } else {
                VStack(spacing: AppSpacing.md) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 36))
                        .foregroundStyle(AppColors.textSecondary)
                    Text(errorMessage ?? NSLocalizedString("Preview unavailable", comment: ""))
                        .font(.appBody)
                        .foregroundStyle(AppColors.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, AppSpacing.lg)
                    Button("Try Again") {
                        previewPolicy.reset()
                        Task { await renderPreview(key: previewRequestKey) }
                    }
                    .font(.appSubheadline)
                    .foregroundStyle(AppColors.accentTeal)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .top) {
            if let downloadError {
                errorBanner(downloadError)
                    .padding(.horizontal)
                    .padding(.top, 8)
            }
        }
        .screenBackground(showRadialGlow: false)
        .navigationTitle("Preview")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await downloadAndShare() }
                } label: {
                    if isDownloadingPDF {
                        ProgressView().scaleEffect(0.8)
                    } else {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                .disabled(isLoading || isDownloadingPDF)
            }
        }
        .task(id: previewRequestKey) {
            guard isActive else { return }
            if renderDebounce > .zero {
                do {
                    try await Task.sleep(for: renderDebounce)
                } catch {
                    return
                }
            }
            await renderPreview(key: previewRequestKey)
        }
        .onChange(of: appState.session?.userId) { _, _ in
            if html != nil { appState.markPDFPreviewSeen() }
        }
        .onChange(of: errorMessage) { _, message in
            if message != nil { onRenderFailed() }
        }
        .onChange(of: isActive) { _, active in
            guard active else { return }
            Task { await renderPreview(key: previewRequestKey) }
        }
        .sheet(isPresented: $showSharePDF, onDismiss: handleShareDismissed) {
            if let url = pdfURL {
                ShareSheet(items: [url]).ignoresSafeArea()
            }
        }
        .exportPaywall(optimizationId: $paywallOptimizationId, entryPoint: "preview") {
            Task { await downloadAndShare() }
        }
        .sheet(isPresented: $showAccountOnboarding) {
            NavigationStack {
                OnboardingView(viewModel: OnboardingViewModel(appState: appState))
            }
        }
    }

    // MARK: - Private

    private func renderPreview(key: String) async {
        guard isActive else { return }
        guard previewPolicy.shouldRender(key: key) else { return }
        previewPolicy.markStarted(key: key)
        var didRender = false
        defer { previewPolicy.markFinished(key: key, didRender: didRender) }

        #if DEBUG
        print("🎨 [PREVIEW] renderPreview start: optId=\(optimizationId) sections=\(sections.count)")
        #endif
        if let cachedHTML = PreviewHTMLCache.html(for: key) {
            html = cachedHTML
            isLoading = false
            errorMessage = nil
            didRender = true
            #if DEBUG
            print("✅ [PREVIEW] using cached rendered HTML")
            #endif
            return
        }

        if !sections.isEmpty {
            html = ResumeHTMLBuilder.build(sections: sections, contact: contact, customization: customization)
            isLoading = false
            errorMessage = nil
            #if DEBUG
            print("✅ [PREVIEW] showing local HTML while backend render finishes")
            #endif
        }

        guard let token = appState.session?.accessToken else {
            if !sections.isEmpty {
                #if DEBUG
                print("✅ [PREVIEW] no token — using local fallback")
                #endif
                didRender = true
            } else {
                #if DEBUG
                print("❌ [PREVIEW] no token — cannot render")
                #endif
                errorMessage = NSLocalizedString("Sign in to preview your resume.", comment: "")
            }
            isLoading = false
            return
        }
        isLoading = sections.isEmpty
        errorMessage = nil
        defer { isLoading = false }
        do {
            let request = StyledResumeHTML.request(
                optimizationId: optimizationId,
                templateId: templateId,
                customization: customization
            )
            let response = try await designService.renderPreview(request, token: token)
            #if DEBUG
            print("🎨 [PREVIEW] renderPreview response: html=\(response.previewHTML?.count ?? 0) chars error=\(response.error ?? "none")")
            #endif
            if let previewHTML = response.previewHTML, !previewHTML.isEmpty {
                #if DEBUG
                print("✅ [PREVIEW] using rendered HTML")
                #endif
                let finalHTML = StyledResumeHTML.applyingDirection(
                    to: previewHTML, sections: sections, contact: contact
                )
                html = finalHTML
                renderedHTML.wrappedValue = finalHTML
                PreviewHTMLCache.store(finalHTML, for: key)
                didRender = true
            } else if !sections.isEmpty {
                #if DEBUG
                print("⚠️ [PREVIEW] backend returned no HTML — using local fallback")
                #endif
                didRender = true
            } else {
                #if DEBUG
                print("❌ [PREVIEW] no html and no sections available")
                #endif
                errorMessage = response.error ?? NSLocalizedString("Preview unavailable. Try downloading the PDF instead.", comment: "")
            }
        } catch where PreviewRenderErrorPolicy.isBenignCancellation(error) {
            // SwiftUI cancels preview tasks during view refreshes; that is not a render failure.
        } catch {
            #if DEBUG
            print("❌ [PREVIEW] renderPreview error: \(error)")
            #endif
            if !sections.isEmpty {
                didRender = true
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Asks for an App Store review after a successful export only. The gate
    /// allows one request per app version and skips internal testers; Apple
    /// applies its own limit (at most 3 prompts a year) on top.
    private func handleShareDismissed() {
        pdfURL = nil
        guard pendingReviewAfterShare else { return }
        pendingReviewAfterShare = false
        guard ReviewPromptGate().claimAfterSuccessfulExport(hasCompletedExport: true) else { return }
        AnalyticsService.shared.track(.appStoreReviewRequested(source: "preview_export_success"))
        requestReview()
    }

    private func downloadAndShare() async {
        isDownloadingPDF = true
        downloadError = nil
        AnalyticsService.shared.track(.exportPdfTapped(optimizationId: optimizationId))
        AnalyticsService.shared.track(.exportStarted(optimizationId: optimizationId))
        defer { isDownloadingPDF = false }
        // The server decides first (StoreKit spec 6.4): no file, styled or not,
        // for an export it refused.
        let unlock: ExportUnlockService.Response
        do {
            unlock = try await appState.authorizeExport(optimizationId: optimizationId)
        } catch {
            AnalyticsService.shared.track(.exportFailed(optimizationId: optimizationId, errorCode: ExportFailureCode.code(for: error)))
            if case ExportCreditsError.creditsRequired = error {
                // This screen has no score to show; the preview is the rule here.
                if let notice = appState.paywallEligibility(requiresScore: false, requiresPreview: errorMessage == nil).notice {
                    downloadError = notice
                } else {
                    paywallOptimizationId = optimizationId
                }
            } else if case ExportCreditsError.accountRequired = error {
                showAccountOnboarding = true
            } else {
                downloadError = (error as? LocalizedError)?.errorDescription ?? NSLocalizedString("Download failed", comment: "")
            }
            return
        }
        // Use the already-rendered styled HTML when available so the exported PDF
        // includes the design template the user selected. This path needs no token.
        var styledHTMLFailureCode: String?
        if let styledHTML = html {
            do {
                let dest = try await HTMLPDFExporter.exportPDF(html: styledHTML, optimizationId: optimizationId)
                pdfURL = dest
                pendingReviewAfterShare = true
                showSharePDF = true
                AnalyticsService.shared.track(.exportSuccess(optimizationId: optimizationId, hasCoverLetter: false, hasScreeningAnswers: false))
                AnalyticsService.shared.track(.exportCompleted(optimizationId: optimizationId, source: unlock.analyticsSource))
                return
            } catch {
                styledHTMLFailureCode = ExportFailureCode.code(for: error)
                previewLogger.error("Preview styled PDF export failed for optimization \(optimizationId, privacy: .public): \(styledHTMLFailureCode ?? "unknown", privacy: .public)")
                // Fall through to backend download on failure.
            }
        }
        do {
            let data = try await appState.callWithFreshToken { token in
                try await PDFExporter.downloadPDFData(optimizationId: optimizationId, token: token)
            }
            let dest = try ExportFileStore.writePDFData(data, optimizationId: optimizationId)
            pdfURL = dest
            pendingReviewAfterShare = true
            showSharePDF = true
            AnalyticsService.shared.track(.exportSuccess(optimizationId: optimizationId, hasCoverLetter: false, hasScreeningAnswers: false))
            AnalyticsService.shared.track(.exportCompleted(optimizationId: optimizationId, source: unlock.analyticsSource))
        } catch {
            let fallbackCode = ExportFailureCode.code(for: error)
            let code = styledHTMLFailureCode.map { "styled_\($0)_fallback_\(fallbackCode)" } ?? fallbackCode
            AnalyticsService.shared.track(.exportFailed(optimizationId: optimizationId, errorCode: code))
            previewLogger.error("Preview backend PDF export failed for optimization \(optimizationId, privacy: .public): \(code, privacy: .public)")
            downloadError = NSLocalizedString("Download failed", comment: "")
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

@MainActor
private enum PreviewHTMLCache {
    private static var storage: [String: String] = [:]
    private static var order: [String] = []
    private static let limit = 12

    static func html(for key: String) -> String? {
        storage[key]
    }

    static func store(_ html: String, for key: String) {
        storage[key] = html
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > limit, let oldest = order.first {
            order.removeFirst()
            storage.removeValue(forKey: oldest)
        }
    }
}

enum PreviewRenderErrorPolicy {
    static func isBenignCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }
}

struct PreviewRequestPolicy {
    private var lastRenderedKey: String?
    private var inFlightKey: String?

    mutating func shouldRender(key: String) -> Bool {
        lastRenderedKey != key && inFlightKey != key
    }

    mutating func markStarted(key: String) {
        inFlightKey = key
    }

    mutating func markFinished(key: String, didRender: Bool) {
        if inFlightKey == key {
            inFlightKey = nil
        }
        if didRender {
            lastRenderedKey = key
        }
    }

    mutating func reset() {
        lastRenderedKey = nil
        inFlightKey = nil
    }
}

struct PreviewActivationPolicy: Sendable {
    /// Minimum visible characters that count as "a résumé is on screen". A rendered
    /// résumé always carries at least a name and one section heading; chrome-only
    /// markup carries none.
    private static let minimumVisibleCharacters = 40

    private var trackedOptimizationIds: Set<String> = []

    mutating func consumeVisibleRender(
        optimizationId: String?,
        renderedHTML: String?,
        isActive: Bool
    ) -> String? {
        guard isActive,
              Self.hasVisibleRenderedContent(renderedHTML),
              let optimizationId = optimizationId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !optimizationId.isEmpty,
              trackedOptimizationIds.insert(optimizationId).inserted else {
            return nil
        }
        return optimizationId
    }

    /// Judges visibility from the markup that actually loaded, not from the separately
    /// fetched `sections` array. The preview renders from the optimization id alone, so
    /// `sections` is empty whenever the detail fetch is slow, empty, or failing — while a
    /// real résumé is on screen. Gating on it suppressed the milestone (WP-51).
    static func hasVisibleRenderedContent(_ renderedHTML: String?) -> Bool {
        guard let renderedHTML else { return false }
        let withoutHeadContent = renderedHTML.replacingOccurrences(
            of: "<(style|script|head)\\b[^>]*>[\\s\\S]*?</\\1>",
            with: " ",
            options: [.regularExpression, .caseInsensitive]
        )
        let visibleText = withoutHeadContent
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return visibleText.count >= Self.minimumVisibleCharacters
    }
}

/// What an on-screen score panel records. `MainTabViewV2` keeps the Optimized tab
/// mounted at zero opacity, so a panel can appear while the user is on Home:
/// that must not count as seen for the paywall rule or for `match_score_viewed`
/// (Codex on #226). The caller asks again when the tab becomes active.
struct ScoreViewPolicy: Sendable {
    struct Outcome: Equatable, Sendable {
        var markSeen = false
        var trackedScore: Int?
    }

    private var didTrackScore = false

    mutating func consume(panelShown: Bool, isActive: Bool, score: Int?) -> Outcome {
        guard panelShown, isActive else { return Outcome() }
        var outcome = Outcome(markSeen: true)
        if !didTrackScore, let score {
            didTrackScore = true
            outcome.trackedScore = score
        }
        return outcome
    }
}

// MARK: - WKWebView wrapper

/// The full résumé page from HTML that is already rendered on screen. Read
/// only: no render request, no export. Used for "View full resume".
struct RenderedResumeHTMLView: View {
    let html: String

    var body: some View {
        WebKitHTMLView(
            html: html,
            baseURL: BackendConfig.apiBaseURL,
            isScrollEnabled: true,
            onLoadSuccess: {},
            onLoadFailure: { message in
                previewLogger.error("Full resume view failed to load: \(message, privacy: .public)")
            }
        )
    }
}

private struct WebKitHTMLView: UIViewRepresentable {
    let html: String
    let baseURL: URL?
    var isScrollEnabled = true
    let onLoadSuccess: @MainActor () -> Void
    let onLoadFailure: @MainActor (String) -> Void

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.scrollView.isScrollEnabled = isScrollEnabled
        webView.scrollView.bounces = true
        webView.backgroundColor = .clear
        webView.isOpaque = false
        return webView
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onLoadSuccess: onLoadSuccess, onLoadFailure: onLoadFailure)
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onLoadSuccess = onLoadSuccess
        context.coordinator.onLoadFailure = onLoadFailure
        webView.scrollView.isScrollEnabled = isScrollEnabled
        guard context.coordinator.lastLoadedHTML != html else { return }
        context.coordinator.lastLoadedHTML = html
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastLoadedHTML: String?
        var onLoadSuccess: @MainActor () -> Void
        var onLoadFailure: @MainActor (String) -> Void

        init(
            onLoadSuccess: @escaping @MainActor () -> Void,
            onLoadFailure: @escaping @MainActor (String) -> Void
        ) {
            self.onLoadSuccess = onLoadSuccess
            self.onLoadFailure = onLoadFailure
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onLoadSuccess()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleFailure(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleFailure(error)
        }

        private func handleFailure(_ error: Error) {
            let nsError = error as NSError
            guard !(nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) else { return }
            lastLoadedHTML = nil
            onLoadFailure(error.localizedDescription)
        }
    }
}

// MARK: - Client-side HTML builder

enum ResumeHTMLBuilder {
    /// Builds a printable resume HTML page from locally loaded sections.
    /// Used as fallback when the backend render-preview endpoint is unavailable.
    static func build(sections: [OptimizedResumeSection], contact: ResumeContact?, customization: DesignCustomization?) -> String {
        let accent = customization?.accentColor ?? "6366F1"
        let displayName = contact?.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = contact?.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let contactLine = contact?.contactLine ?? ""
        let headerHTML: String
        if displayName.isEmpty && title.isEmpty && contactLine.isEmpty {
            headerHTML = ""
        } else {
            headerHTML = """
            <div class="resume-header">
              \(displayName.isEmpty ? "" : "<div class=\"resume-name\">\(displayName)</div>")
              \(title.isEmpty ? "" : "<div class=\"resume-title\">\(title)</div>")
              \(contactLine.isEmpty ? "" : "<div class=\"resume-contact\">\(contactLine)</div>")
            </div>
            <hr class="divider">
            """
        }
        var body = ""
        for section in sections {
            let title = section.type.displayName.uppercased()
            let content = section.body
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { line -> String in
                    let l = String(line)
                    if l.hasPrefix("•") || l.hasPrefix("-") {
                        return "<li>\(l.dropFirst().trimmingCharacters(in: .whitespaces))</li>"
                    }
                    return l.isEmpty ? "<br>" : "<p>\(l)</p>"
                }
                .joined()
            let wrapped = content.contains("<li>")
                ? "<ul>\(content)</ul>"
                : content
            body += """
            <h2>\(title)</h2>
            <div class="section">\(wrapped)</div>
            <hr class="divider">
            """
        }

        // RTL résumés (Hebrew content) need a flipped document direction, a
        // Hebrew-capable font, and logical list indentation on the right.
        let isRTL = ResumeTextDirection.isRTL(sections: sections, contact: contact)
        let dirAttr = isRTL ? " dir=\"rtl\"" : ""
        let bodyDirection = isRTL ? "direction: rtl; text-align: right; " : ""
        let fontFamily = isRTL ? ResumeHTMLDirection.hebrewFontStack : "Georgia, serif"
        let listIndent = isRTL ? "margin-right: 16px;" : "margin-left: 16px;"

        return """
        <!DOCTYPE html>
        <html\(dirAttr)>
        <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
          * { box-sizing: border-box; margin: 0; padding: 0; }
          body { \(bodyDirection)font-family: \(fontFamily); font-size: 10pt; color: #1a1a1a; background: #fff; padding: 36px 44px; line-height: 1.5; }
          .resume-header { text-align: center; padding-bottom: 10px; }
          .resume-name { font-size: 18pt; font-weight: bold; color: #1a1a1a; letter-spacing: 0.5px; }
          .resume-title { font-size: 10pt; color: #333; margin-top: 3px; }
          .resume-contact { font-size: 9pt; color: #555; margin-top: 4px; }
          .divider { border: none; border-top: 1.5px solid #\(accent); margin: 12px 0 8px; }
          h2 { font-size: 9pt; font-weight: bold; text-transform: uppercase; letter-spacing: 1.2px; color: #\(accent); margin-bottom: 6px; }
          .section p { margin-bottom: 4px; font-size: 9.5pt; }
          .section ul { \(listIndent) }
          .section li { margin-bottom: 3px; font-size: 9.5pt; }
          .section br { display: block; margin: 2px 0; }
        </style>
        </head>
        <body>
        \(headerHTML)
        \(body)
        </body>
        </html>
        """
    }
}
