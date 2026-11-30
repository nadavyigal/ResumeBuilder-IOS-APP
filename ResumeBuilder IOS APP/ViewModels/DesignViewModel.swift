import Foundation
import Observation

@Observable
@MainActor
final class DesignViewModel {
    var templates: [DesignTemplate] = []
    var selectedTemplateId: String? = nil
    var customization = DesignCustomization.default
    var activeCategory = "traditional"
    var isLoading = false
    var isApplying = false
    var isUndoing = false
    var errorMessage: String? = nil

    /// Style customization audit rows (`GET /api/v1/styles/history`).
    var styleHistory: [StyleHistoryEntryDTO] = []
    /// True after a successful `Apply Design` this session (enables `design/undo` fallback).
    private(set) var didApplyCustomization = false

    private(set) var optimizationId: String?
    private let designService: any ResumeDesignServiceProtocol
    private var preferredTemplate: GalleryTemplate?
    private let apiClient = RuntimeServices.sharedAPIClient
    private var templatesByCategory: [String: [DesignTemplate]] = [:]
    private var loadingCategories: Set<String> = []
    private var didLoadInitialAssignment = false
    /// The assignment load already running, so a second caller waits for it
    /// instead of starting another one or reading the state too early.
    private var assignmentLoad: Task<Void, Never>?

    init(
        optimizationId: String?,
        preferredTemplate: GalleryTemplate? = nil,
        designService: any ResumeDesignServiceProtocol = RuntimeServices.resumeDesignService()
    ) {
        self.optimizationId = optimizationId
        self.preferredTemplate = preferredTemplate
        self.designService = designService
        if let preferredTemplate {
            activeCategory = preferredTemplate.category
        }
    }

    var selectedTemplate: DesignTemplate? {
        templates.first { $0.id == selectedTemplateId }
    }

    /// Undo last design step: prefers `styles/revert` when history has a prior customization, otherwise `design/undo`.
    var canUndoDesign: Bool {
        guard optimizationId != nil else { return false }
        return styleHistory.count >= 2 || didApplyCustomization
    }

    /// Called when a new optimization completes — resets template state so the next design load uses the fresh ID.
    func setOptimizationId(_ id: String) {
        optimizationId = id
        templates = []
        selectedTemplateId = nil
        customization = .default
        didApplyCustomization = false
        styleHistory = []
        didLoadInitialAssignment = false
        assignmentLoad = nil
    }

    func loadTemplates(token: String?) async {
        guard let token else { return }
        if !didLoadInitialAssignment, let optId = optimizationId {
            didLoadInitialAssignment = true
            await loadCurrentAssignment(
                optimizationId: optId,
                token: token,
                shouldSyncCategory: preferredTemplate == nil
            )
        }
        let category = activeCategory
        if preferredTemplate == nil, let cached = templatesByCategory[category] {
            showTemplates(cached, in: category)
            return
        }
        guard !loadingCategories.contains(category) else { return }
        loadingCategories.insert(category)
        isLoading = true
        defer {
            loadingCategories.remove(category)
            if activeCategory == category {
                isLoading = false
            }
        }
        do {
            let loadedTemplates = try await designService.templates(category: category, token: token)
            templatesByCategory[category] = loadedTemplates
            guard activeCategory == category else { return }
            showTemplates(loadedTemplates, in: category)
        } catch {
            if activeCategory == category {
                errorMessage = userFacingMessage(for: error)
            }
        }
    }

    private func showTemplates(_ available: [DesignTemplate], in category: String) {
        templates = available
        if let preferredTemplate, preferredTemplate.category == category {
            self.preferredTemplate = nil
            if let matching = available.first(where: { $0.slug == preferredTemplate.rawValue }) {
                selectedTemplateId = matching.id
                return
            }
        }
        if selectedTemplate?.category != category {
            selectedTemplateId = available.first?.id
        }
    }

    /// `forceRefresh`: the user just saved a design elsewhere. Wait out a first load
    /// still running (it may have started before the save), then fetch again.
    func loadCurrentAssignment(token: String?, forceRefresh: Bool = false) async {
        guard let token, let optId = optimizationId else { return }
        // Join only the first load. A later call is a refresh and has to hit the server again,
        // otherwise a preview refresh would keep the previous design.
        if !didLoadInitialAssignment, let assignmentLoad {
            await assignmentLoad.value
            if didLoadInitialAssignment && !forceRefresh { return }
        }
        let load = Task { @MainActor in
            let result = await self.loadCurrentAssignment(optimizationId: optId, token: token, shouldSyncCategory: true)
            if result == .ready {
                self.didLoadInitialAssignment = true
            }
        }
        assignmentLoad = load
        await load.value
    }

    /// The template and customization an export should use. Waits out the saved-design
    /// load when it is still running, and does not refetch once that load has finished,
    /// so a template the user picked afterwards is kept. An expired token is not treated
    /// as "no saved design": the caller supplies a refreshed token and the load runs once more.
    func exportDesignSettings(
        token: String?,
        refreshedToken: @MainActor () async -> String? = { nil }
    ) async -> (templateId: String?, customization: DesignCustomization)? {
        if !didLoadInitialAssignment {
            await loadCurrentAssignment(token: token)
        }
        // Retry only a session whose token was rejected. A guest has no token,
        // and refreshing without a session signs out and clears their local
        // progress (Codex P1 on d77b6a4).
        if !didLoadInitialAssignment, token != nil {
            await loadCurrentAssignment(token: await refreshedToken())
        }
        // A saved design that could not be read is not "no saved design":
        // return nothing instead of the default template (Codex P2 on d77b6a4).
        guard didLoadInitialAssignment else { return nil }
        return (selectedTemplateId, customization)
    }

    func selectCategory(_ category: String) {
        guard activeCategory != category else { return }
        preferredTemplate = nil
        activeCategory = category
        if let cached = templatesByCategory[category] {
            templates = cached
            selectedTemplateId = cached.first?.id
        } else {
            templates = []
            selectedTemplateId = nil
        }
    }

    func selectTemplate(_ templateId: String) {
        selectedTemplateId = templateId
    }

    private enum AssignmentLoadResult {
        case ready
        case unauthorized
        case failed
    }

    @discardableResult
    private func loadCurrentAssignment(optimizationId optId: String, token: String, shouldSyncCategory: Bool) async -> AssignmentLoadResult {
        do {
            guard let assignment = try await designService.currentAssignment(optimizationId: optId, token: token) else { return .ready }
            if let template = assignment.template {
                templatesByCategory[template.category] = mergeTemplate(template, into: templatesByCategory[template.category] ?? [])
                if shouldSyncCategory, activeCategory != template.category {
                    activeCategory = template.category
                }
                if activeCategory == template.category {
                    templates = mergeTemplate(template, into: templates)
                }
                selectedTemplateId = template.id
            }
            if let customizationValue = assignment.customization,
               let decoded = Self.designCustomization(from: customizationValue) {
                customization = decoded
            }
            didApplyCustomization = true
            return .ready
        } catch let apiError as APIClientError {
            if case .serverError(let status, _) = apiError, status == 404 {
                return .ready
            }
            if case .unauthorized = apiError {
                return .unauthorized
            }
            return .failed
        } catch {
            return .failed
        }
    }

    func loadStyleHistory(token: String?) async {
        guard let token, let optId = optimizationId else { return }
        do {
            let env: StyleHistoryEnvelope = try await apiClient.getWithQuery(
                endpoint: .stylesHistory(optimizationId: optId),
                token: token
            )
            styleHistory = env.history
        } catch {
            // Non-fatal: table may be empty or endpoint unavailable in some environments.
            styleHistory = []
        }
    }

    func applyDesign(token: String?) async -> Bool {
        guard let token, let optId = optimizationId else { return false }
        guard !isLoading else {
            errorMessage = NSLocalizedString("Design templates are still loading. Try again in a moment.", comment: "")
            return false
        }
        guard let templateId = selectedTemplateId else {
            errorMessage = NSLocalizedString("Choose a design template first.", comment: "")
            return false
        }
        isApplying = true
        errorMessage = nil
        defer { isApplying = false }
        do {
            let ok = try await designService.applyCustomization(
                optimizationId: optId,
                templateId: templateId,
                customization: customization,
                token: token
            )
            if ok {
                didApplyCustomization = true
                styleHistory = []
                await loadCurrentAssignment(optimizationId: optId, token: token, shouldSyncCategory: true)
            }
            return ok
        } catch {
            errorMessage = userFacingMessage(for: error)
            return false
        }
    }

    func undoLastDesign(token: String?) async {
        guard let token, let optId = optimizationId else { return }
        isUndoing = true
        errorMessage = nil
        defer { isUndoing = false }
        do {
            if styleHistory.count >= 2, let prevId = styleHistory[1].customizationId {
                let body: [String: Any] = [
                    "optimization_id": optId,
                    "customization_id": prevId,
                ]
                let res: StyleRevertResponseDTO = try await apiClient.postJSON(
                    endpoint: .stylesRevert,
                    body: body,
                    token: token
                )
                if res.success == false {
                    throw APIClientError.serverError(status: 400, message: res.error ?? NSLocalizedString("Revert failed", comment: ""))
                }
            } else {
                let res: DesignUndoResponseDTO = try await apiClient.postJSON(
                    endpoint: .designUndo(optimizationId: optId),
                    body: [:],
                    token: token
                )
                if let err = res.error, !err.isEmpty {
                    throw APIClientError.serverError(status: 400, message: err)
                }
            }
            styleHistory = []
            await loadCurrentAssignment(optimizationId: optId, token: token, shouldSyncCategory: true)
        } catch {
            errorMessage = userFacingMessage(for: error)
        }
    }

    private func mergeTemplate(_ template: DesignTemplate, into existing: [DesignTemplate]) -> [DesignTemplate] {
        var merged = existing.filter { $0.id != template.id }
        merged.insert(template, at: 0)
        return merged
    }

    private static func designCustomization(from value: JSONValue) -> DesignCustomization? {
        guard case .object(let root) = value else { return nil }
        let accent =
            root["accent_color"]?.stringValue
            ?? root["accentColor"]?.stringValue
            ?? root["color_scheme"]?["accent"]?.stringValue
            ?? root["color_scheme"]?["primary"]?.stringValue
        let fontStyle =
            root["font_style"]?.stringValue
            ?? root["fontStyle"]?.stringValue
            ?? fontStyle(from: root["font_family"])
        let spacing =
            root["spacing"]?.numberValue
            ?? spacingValue(from: root["spacing"])

        return DesignCustomization(
            spacing: min(1, max(0, spacing ?? DesignCustomization.default.spacing)),
            accentColor: (accent ?? DesignCustomization.default.accentColor).replacingOccurrences(of: "#", with: ""),
            fontStyle: fontStyle ?? DesignCustomization.default.fontStyle
        )
    }

    private static func fontStyle(from value: JSONValue?) -> String? {
        guard case .object(let fonts) = value else { return nil }
        let merged = [
            fonts["heading"]?.stringValue,
            fonts["body"]?.stringValue,
        ]
        .compactMap { $0 }
        .joined(separator: " ")
        .lowercased()
        if merged.contains("georgia") { return "classic" }
        if merged.contains("system") { return "minimal" }
        if merged.isEmpty { return nil }
        return "modern"
    }

    private static func spacingValue(from value: JSONValue?) -> Double? {
        guard case .object(let spacing) = value else { return nil }
        let lineHeightString = spacing["line_height"]?.stringValue ?? spacing["lineHeight"]?.stringValue
        let lineHeight = lineHeightString.flatMap(Double.init)
        if let lineHeight {
            if lineHeight <= 1.4 { return 0.2 }
            if lineHeight >= 1.6 { return 0.8 }
            return 0.5
        }
        let gap = spacing["section_gap"]?.stringValue ?? ""
        if gap.contains("10") { return 0.2 }
        if gap.contains("22") { return 0.8 }
        return nil
    }

    private func userFacingMessage(for error: Error) -> String {
        if let apiError = error as? APIClientError {
            return apiError.userFacingMessage
        }
        return error.localizedDescription
    }
}
