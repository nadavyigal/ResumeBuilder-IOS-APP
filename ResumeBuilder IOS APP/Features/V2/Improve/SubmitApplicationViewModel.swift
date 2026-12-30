import Foundation
import Observation
import OSLog

@MainActor
protocol SubmitResumePDFProviding: AnyObject {
    var optimizationIdentifier: String? { get }
    var jobTitle: String? { get }
    var company: String? { get }
    var contact: ResumeContact? { get }
    var jobURLString: String? { get }

    func refreshSubmitPackageContext(token: String?) async
    func downloadPDF(token: String?) async throws -> URL
}

extension OptimizedResumeViewModel: SubmitResumePDFProviding {}

struct SubmitApplicationPackage: Identifiable, Sendable {
    let id = UUID()
    var application: ApplicationItem?
    // The API inserts the row before attachments. Retry only the unfinished work
    // for this draft. A fresh sheet has its own package and no pending row.
    fileprivate var pendingApplication: ApplicationItem? = nil
    let optimizationId: String
    let jobTitle: String
    let companyName: String
    let sourceURLString: String?
    let resumePDFURL: URL
    let coverLetterText: String
    let screeningAnswers: [ExpertScreeningAnswer]
    let jobURL: URL?
    /// Absent when the letter came from a record written before run ids were stored.
    /// The text is still usable; there is simply no run to apply server-side.
    let coverLetterRunId: String?
    let coverLetterSelectionIndex: Int
    let screeningRunId: String?
}

@Observable
@MainActor
final class SubmitApplicationViewModel: Identifiable {
    var jobTitle: String
    var companyName: String
    var sourceURLString = ""
    var coverLetterContext = ""
    var isSubmitting = false
    var isSavingPackage = false
    var errorMessage: String?
    var package: SubmitApplicationPackage?

    private weak var resumeProvider: (any SubmitResumePDFProviding)?
    private let applicationService: any ApplicationTrackingServiceProtocol
    private let expertService: any ExpertWorkflowServiceProtocol
    /// What the user already generated in Expert. Passed in rather than read from
    /// `AppState` so the reuse decision stays testable without a view.
    private let storedArtifacts: SubmitPackageCacheRecord?
    private static let logger = Logger(subsystem: "ResumeBuilder", category: "SubmitPackage")

    init(
        resumeProvider: any SubmitResumePDFProviding,
        applicationService: any ApplicationTrackingServiceProtocol = ApplicationTrackingService(),
        expertService: any ExpertWorkflowServiceProtocol = ExpertWorkflowService(),
        storedArtifacts: SubmitPackageCacheRecord? = nil
    ) {
        self.resumeProvider = resumeProvider
        self.applicationService = applicationService
        self.expertService = expertService
        self.storedArtifacts = storedArtifacts
        self.jobTitle = resumeProvider.jobTitle ?? ""
        self.companyName = resumeProvider.company ?? ""
        self.sourceURLString = resumeProvider.jobURLString ?? ""
    }

    var canSubmit: Bool {
        resumeProvider?.optimizationIdentifier != nil
            && !isSubmitting
    }

    var missingContextMessage: String? {
        let missingRole = jobTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let missingCompany = companyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch (missingRole, missingCompany) {
        case (true, true):
            return NSLocalizedString("Role and company were not detected. You can edit them, or the package will use safe placeholders.", comment: "")
        case (true, false):
            return NSLocalizedString("Role was not detected. You can edit it, or the package will use Target Role.", comment: "")
        case (false, true):
            return NSLocalizedString("Company was not detected. You can edit it, or the package will use Company not specified.", comment: "")
        case (false, false):
            return nil
        }
    }

    func clearError() {
        errorMessage = nil
    }

    func submit(token: String?) async {
        guard let token else {
            errorMessage = NSLocalizedString("Please sign in first.", comment: "")
            return
        }
        guard let resumeProvider, let optimizationId = resumeProvider.optimizationIdentifier else {
            errorMessage = NSLocalizedString("Optimization is not ready yet.", comment: "")
            return
        }

        await resumeProvider.refreshSubmitPackageContext(token: token)
        applyProviderContextIfNeeded()

        let trimmedJobTitle = jobTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCompany = companyName.trimmingCharacters(in: .whitespacesAndNewlines)
        let packageJobTitle = trimmedJobTitle.isEmpty ? NSLocalizedString("Target Role", comment: "") : trimmedJobTitle
        let packageCompany = trimmedCompany.isEmpty ? NSLocalizedString("Company not specified", comment: "") : trimmedCompany

        isSubmitting = true
        errorMessage = nil
        package = nil
        defer { isSubmitting = false }

        do {
            Self.logger.info("Submit package start optimizationId=\(optimizationId)")
            let resumeURL = try await resumeProvider.downloadPDF(token: token)
            Self.logger.info("Submit package PDF ready")

            // Anything the user already generated in Expert is reused as-is. Running it
            // again costs a second premium run and lets the two surfaces disagree about
            // what the cover letter says.
            let reusableCoverLetter = reusableCoverLetter
            let reusableScreening = reusableScreening

            // Only what is genuinely missing runs, and those runs stay parallel.
            async let coverLetterRunTask: ExpertWorkflowRunCreateResponseDTO? = reusableCoverLetter == nil
                ? try await expertService.run(
                    type: .coverLetterArchitect,
                    optimizationId: optimizationId,
                    token: token,
                    evidenceInputs: coverLetterEvidence
                )
                : nil
            async let screeningRunTask: ExpertWorkflowRunCreateResponseDTO? = reusableScreening == nil
                ? try await expertService.run(
                    type: .screeningAnswerStudio,
                    optimizationId: optimizationId,
                    token: token,
                    evidenceInputs: [:]
                )
                : nil

            let coverLetterRun = try await coverLetterRunTask
            let screeningRun = try? await screeningRunTask ?? nil
            Self.logger.info(
                "Submit package expert workflows settled reusedCoverLetter=\(reusableCoverLetter != nil) reusedScreening=\(reusableScreening != nil)"
            )

            let coverLetterResult: (text: String, runId: String?, selectionIndex: Int)
            if let reusableCoverLetter {
                coverLetterResult = reusableCoverLetter
            } else if let coverLetterRun {
                let parsed = ExpertReportParsing.parsedOutput(from: coverLetterRun.output)
                let selectedIndex = clampedCoverLetterIndex(parsed.recommendedIndex, count: parsed.coverLetterVariants.count)
                let text = selectedIndex.flatMap { parsed.coverLetterVariants[safe: $0]?.letter }
                    ?? firstString(in: coverLetterRun.output, keys: ["letter", "body", "cover_letter", "text", "content", "full_letter"])
                    ?? ""
                coverLetterResult = (text, coverLetterRun.runId, selectedIndex ?? 0)
            } else {
                throw SubmitApplicationError.emptyCoverLetter
            }
            guard !coverLetterResult.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw SubmitApplicationError.emptyCoverLetter
            }

            // Extract screening answers for the package preview. Persistence happens only
            // after the user confirms saving the package to Me.
            var screeningAnswers: [ExpertScreeningAnswer] = []
            var screeningRunId: String?
            if let reusableScreening {
                screeningAnswers = reusableScreening.answers
                screeningRunId = reusableScreening.runId
            } else if let screeningRun {
                let generatedAnswers = ExpertReportParsing.parsedOutput(from: screeningRun.output).screeningAnswers
                if !generatedAnswers.isEmpty {
                    screeningAnswers = generatedAnswers
                    screeningRunId = screeningRun.runId
                }
            }

            let coverLetter = coverLetterResult.text
            let selectedIndex: Int? = coverLetterResult.selectionIndex

            package = SubmitApplicationPackage(
                application: nil,
                optimizationId: optimizationId,
                jobTitle: packageJobTitle,
                companyName: packageCompany,
                sourceURLString: normalizedSourceURLString,
                resumePDFURL: resumeURL,
                coverLetterText: coverLetter,
                screeningAnswers: screeningAnswers,
                jobURL: normalizedSourceURL,
                coverLetterRunId: coverLetterResult.runId,
                coverLetterSelectionIndex: selectedIndex ?? 0,
                screeningRunId: screeningRunId
            )
            Self.logger.info("Submit package ready")
        } catch let error as SubmitApplicationError {
            errorMessage = error.localizedDescription
        } catch let apiError as APIClientError {
            errorMessage = apiError.userFacingMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func savePackageToMe(token: String?) async {
        guard let token else {
            errorMessage = NSLocalizedString("Please sign in first.", comment: "")
            return
        }
        guard var package else {
            errorMessage = NSLocalizedString("Create the package before saving it to Me.", comment: "")
            return
        }
        guard package.application == nil, !isSavingPackage else { return }

        isSavingPackage = true
        errorMessage = nil
        defer { isSavingPackage = false }

        do {
            let application: ApplicationItem
            if let pending = package.pendingApplication {
                application = pending
            } else {
                application = try await applicationService.createApplication(
                    ApplicationCreateRequest(
                        jobTitle: package.jobTitle,
                        companyName: package.companyName,
                        sourceURL: package.sourceURLString,
                        status: "saved",
                        optimizationId: package.optimizationId,
                        optimizedResumeId: package.optimizationId,
                        jobExtraction: packageJobExtraction(from: package),
                        contact: contactJSON(from: resumeProvider?.contact)
                    ),
                    token: token
                )
                Self.logger.info("Submit package application created id=\(application.id)")
                package.pendingApplication = application
                self.package = package
            }
            try await applicationService.attachOptimized(
                applicationId: application.id,
                optimizedResumeId: package.optimizationId,
                token: token
            )

            // A record written before run ids were stored still carries the letter text,
            // which reaches the application through `jobExtraction`. There is simply no
            // run to apply or attach, and that must not fail the save.
            if let coverLetterRunId = package.coverLetterRunId {
                _ = try await expertService.apply(
                    runId: coverLetterRunId,
                    workflowType: .coverLetterArchitect,
                    token: token,
                    selectionIndex: package.coverLetterSelectionIndex,
                    screeningSelectedIndices: nil,
                    selectedFields: nil,
                    acceptScoreDecrease: false
                )
                _ = try await applicationService.saveExpertReport(
                    applicationId: application.id,
                    runId: coverLetterRunId,
                    token: token
                )
                Self.logger.info("Submit package cover letter saved")
            } else {
                Self.logger.info("Submit package cover letter has no run id; text saved with the application only")
            }

            if let screeningRunId = package.screeningRunId, !package.screeningAnswers.isEmpty {
                do {
                    _ = try await expertService.apply(
                        runId: screeningRunId,
                        workflowType: .screeningAnswerStudio,
                        token: token,
                        selectionIndex: nil,
                        screeningSelectedIndices: package.screeningAnswers.map(\.id),
                        selectedFields: nil,
                        acceptScoreDecrease: false
                    )
                    _ = try await applicationService.saveExpertReport(
                        applicationId: application.id,
                        runId: screeningRunId,
                        token: token
                    )
                } catch {
                    // Screening persistence is useful, but the package is still valid with
                    // the optimized resume, job link, and cover letter.
                }
            }

            package.pendingApplication = nil
            package.application = packageApplication(from: application, package: package)
            self.package = package
            Self.logger.info("Submit package saved to Me")
            AnalyticsService.shared.track(.submitPackageSaved(hasCoverLetter: !package.coverLetterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        } catch let apiError as APIClientError {
            errorMessage = apiError.userFacingMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyProviderContextIfNeeded() {
        guard let resumeProvider else { return }
        if jobTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let providerJobTitle = resumeProvider.jobTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !providerJobTitle.isEmpty {
            jobTitle = providerJobTitle
        }
        if companyName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let providerCompany = resumeProvider.company?.trimmingCharacters(in: .whitespacesAndNewlines),
           !providerCompany.isEmpty {
            companyName = providerCompany
        }
        if sourceURLString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let providerURL = resumeProvider.jobURLString?.trimmingCharacters(in: .whitespacesAndNewlines),
           !providerURL.isEmpty {
            sourceURLString = providerURL
        }
    }

    private func packageApplication(from application: ApplicationItem, package: SubmitApplicationPackage) -> ApplicationItem {
        ApplicationItem(
            id: application.id,
            jobTitle: application.jobTitle ?? package.jobTitle,
            companyName: application.companyName ?? package.companyName,
            appliedDate: application.appliedDate,
            status: application.status ?? "saved",
            applyClickedAt: application.applyClickedAt,
            atsScore: application.atsScore,
            optimizationId: application.optimizationId ?? package.optimizationId,
            optimizedResumeURL: application.optimizedResumeURL,
            optimizedResumeId: application.optimizedResumeId ?? package.optimizationId,
            sourceURL: application.sourceURL ?? package.sourceURLString,
            jobExtraction: application.jobExtraction,
            contact: application.contact
        )
    }

    private var normalizedSourceURLString: String? {
        let trimmed = sourceURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var normalizedSourceURL: URL? {
        guard let raw = normalizedSourceURLString else { return nil }
        if let url = URL(string: raw), url.scheme != nil {
            return url
        }
        return URL(string: "https://\(raw)")
    }

    /// A stored cover letter, unless the user typed notes for this package — notes are a
    /// request for a new letter, and reusing the old one would silently discard them.
    private var reusableCoverLetter: (text: String, runId: String?, selectionIndex: Int)? {
        guard coverLetterEvidence.isEmpty,
              let record = storedArtifacts,
              let text = record.coverLetterText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else { return nil }
        return (text, record.coverLetterRunId, record.coverLetterSelectionIndex ?? 0)
    }

    private var reusableScreening: (answers: [ExpertScreeningAnswer], runId: String?)? {
        guard let record = storedArtifacts, !record.screeningAnswers.isEmpty else { return nil }
        return (
            record.screeningAnswers.map {
                ExpertScreeningAnswer(
                    id: $0.id,
                    question: $0.question,
                    answer: $0.answer,
                    evidenceUsed: $0.evidenceUsed,
                    confidenceNote: $0.confidenceNote
                )
            },
            record.screeningRunId
        )
    }

    private var coverLetterEvidence: [String: JSONValue] {
        let trimmed = coverLetterContext.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? [:] : ["user_context": .string(trimmed)]
    }

    private func clampedCoverLetterIndex(_ index: Int?, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let raw = index ?? 0
        return min(max(raw, 0), count - 1)
    }

    private func contactJSON(from contact: ResumeContact?) -> JSONValue? {
        guard let contact, contact.hasDisplayableValue else { return nil }
        var object: [String: JSONValue] = [:]
        if let name = contact.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            object["name"] = .string(name)
        }
        if let title = contact.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            object["title"] = .string(title)
        }
        if let email = contact.email?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty {
            object["email"] = .string(email)
        }
        if let phone = contact.phone?.trimmingCharacters(in: .whitespacesAndNewlines), !phone.isEmpty {
            object["phone"] = .string(phone)
        }
        if let location = contact.location?.trimmingCharacters(in: .whitespacesAndNewlines), !location.isEmpty {
            object["location"] = .string(location)
        }
        if let linkedin = contact.linkedin?.trimmingCharacters(in: .whitespacesAndNewlines), !linkedin.isEmpty {
            object["linkedin"] = .string(linkedin)
        }
        if let portfolio = contact.portfolio?.trimmingCharacters(in: .whitespacesAndNewlines), !portfolio.isEmpty {
            object["portfolio"] = .string(portfolio)
        }
        return object.isEmpty ? nil : .object(object)
    }

    private func packageJobExtraction(from package: SubmitApplicationPackage) -> JSONValue {
        var submitPackage: [String: JSONValue] = [
            "optimization_id": .string(package.optimizationId),
            "cover_letter_text": .string(package.coverLetterText),
            "screening_answers": .array(
                package.screeningAnswers.map { answer in
                    .object([
                        "id": .number(Double(answer.id)),
                        "question": .string(answer.question),
                        "answer": .string(answer.answer),
                        "evidence_used": .array(answer.evidenceUsed.map { .string($0) }),
                        "confidence_note": answer.confidenceNote.map(JSONValue.string) ?? .null,
                    ])
                }
            ),
        ]
        if let sourceURLString = package.sourceURLString?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sourceURLString.isEmpty {
            submitPackage["source_url"] = .string(sourceURLString)
            submitPackage["job_url"] = .string(sourceURLString)
        }
        return .object([
            // The list endpoint fills missing extraction labels from the job link.
            // Preserve the values the user entered in the tracking form.
            "job_title": .string(package.jobTitle),
            "company_name": .string(package.companyName),
            "job_url": package.sourceURLString.map(JSONValue.string) ?? .null,
            "source_url": package.sourceURLString.map(JSONValue.string) ?? .null,
            "submit_package": .object(submitPackage),
        ])
    }

    private func firstString(in value: JSONValue, keys: [String]) -> String? {
        guard case .object(let object) = value else { return nil }
        for key in keys {
            if let string = object[key]?.stringValue {
                return string
            }
        }
        for child in object.values {
            if let found = firstString(in: child, keys: keys) {
                return found
            }
        }
        return nil
    }
}

enum SubmitApplicationError: LocalizedError, Sendable {
    case emptyCoverLetter

    var errorDescription: String? {
        switch self {
        case .emptyCoverLetter:
            return NSLocalizedString("The cover letter response was empty. Please try again.", comment: "")
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
