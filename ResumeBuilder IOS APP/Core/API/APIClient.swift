import Foundation
import OSLog

enum APIClientError: Error, LocalizedError {
    case unauthorized
    case paymentRequired
    case serverError(status: Int, message: String)
    case invalidResponse
    case invalidURL(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return NSLocalizedString("Unauthorized", comment: "")
        case .paymentRequired:
            return NSLocalizedString("You have no PDF downloads left.", comment: "Any route answered 402")
        case .serverError(let status, let message):
            return String(format: NSLocalizedString("Server error (%lld): %@", comment: ""), status, message)
        case .invalidResponse:
            return NSLocalizedString("Invalid server response", comment: "")
        case .invalidURL(let path):
            return String(format: NSLocalizedString("Invalid URL for endpoint: %@", comment: ""), path)
        }
    }
}

extension APIClientError {
    nonisolated var isNotFound: Bool {
        if case .serverError(let status, _) = self {
            return status == 404
        }
        return false
    }

    /// The server fetched the job link and found no usable post (a login wall, a
    /// dead page). The body also carries a code, but only its text reaches here.
    nonisolated var isUnreadableJobLink: Bool {
        guard case .serverError(422, let message) = self else { return false }
        return message.localizedCaseInsensitiveContains("read that job link")
    }

    nonisolated var userFacingMessage: String {
        switch self {
        case .serverError(_, let message):
            return message.strippingHTMLTags().isEmpty ? localizedDescription : message.strippingHTMLTags()
        default:
            return localizedDescription
        }
    }
}

private extension String {
    nonisolated func strippingHTMLTags() -> String {
        replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct HTTPDataResponse: Sendable {
    let data: Data
    let statusCode: Int
}

struct APIClient: Sendable {
    var baseURL: URL = BackendConfig.apiBaseURL
    var session: URLSession = .shared
    private let authenticatedReadSession: URLSession
    var longRunningSession: URLSession?
    var requestTimeout: TimeInterval = 30
    /// Asked before every POST to an OpenAI-backed route (App Review 5.1.2(i)).
    var consentGate: AIConsentGate = .live
    private let logger = Logger(subsystem: "ResumeBuilder", category: "APIClient")

    init(
        baseURL: URL = BackendConfig.apiBaseURL,
        session: URLSession = .shared,
        longRunningSession: URLSession? = nil,
        requestTimeout: TimeInterval = 30,
        consentGate: AIConsentGate = .live
    ) {
        self.baseURL = baseURL
        self.session = session
        self.authenticatedReadSession = session === URLSession.shared ? Self.uncachedReadSession : session
        self.longRunningSession = longRunningSession
        self.requestTimeout = requestTimeout
        self.consentGate = consentGate
    }

    // Authorization alone does not partition Foundation's shared URL cache.
    private static let uncachedReadSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    // Long-lived session for upload-resume: AI optimization can take 60-90s.
    private static let uploadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 600
        return URLSession(configuration: config)
    }()

    func supabaseIdentityDebugSummary(session: AuthSession?) -> String {
        let projectRef = BackendConfig.supabaseURL.host?
            .components(separatedBy: ".")
            .first ?? "unknown"
        return "Supabase: \(projectRef)\nUser: \(session?.userId ?? "not signed in")"
    }

    func postJSON<T: Decodable>(
        endpoint: Endpoint,
        body: [String: Any],
        token: String?,
        timeout: TimeInterval? = nil
    ) async throws -> T {
        try await consentGate.require(endpoint)
        var request = URLRequest(url: try url(for: endpoint), timeoutInterval: timeout ?? requestTimeout)
        request.setValue(ResumelyClientHeader.value, forHTTPHeaderField: ResumelyClientHeader.name)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        // Use the long-running session when a custom timeout is requested so the
        // session-level timeoutIntervalForRequest is also extended — not just the
        // per-request value. This matches the uploadResume pattern.
        let activeSession = timeout != nil ? (longRunningSession ?? Self.uploadSession) : session
        return try await send(request, using: activeSession)
    }

    /// POST that returns the status and body of every answer instead of folding
    /// errors into `APIClientError`. For the payment endpoints, whose callers must
    /// tell apart codes the shared mapping merges (401 `account_required` is not
    /// a stale token; 409 `transaction_revoked` is final).
    func postJSONResponse(
        endpoint: Endpoint,
        body: [String: Any],
        token: String?,
        timeout: TimeInterval? = nil
    ) async throws -> HTTPDataResponse {
        try await consentGate.require(endpoint)
        var request = URLRequest(url: try url(for: endpoint), timeoutInterval: timeout ?? requestTimeout)
        request.setValue(ResumelyClientHeader.value, forHTTPHeaderField: ResumelyClientHeader.name)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        logger.info("HTTP start POST \(request.url?.absoluteString ?? "unknown-url")")
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw APIClientError.invalidResponse }
        logger.info("HTTP response status=\(httpResponse.statusCode) bytes=\(data.count)")
        return HTTPDataResponse(data: data, statusCode: httpResponse.statusCode)
    }

    /// Chat & other endpoints that encode arrays of heterogeneous field objects reliably via `Any`.
    func postJSONObject<T: Decodable>(
        endpoint: Endpoint,
        bodyObject: [String: Any],
        token: String?,
        timeout: TimeInterval? = nil
    ) async throws -> T {
        try await consentGate.require(endpoint)
        var request = URLRequest(url: try url(for: endpoint), timeoutInterval: timeout ?? requestTimeout)
        request.setValue(ResumelyClientHeader.value, forHTTPHeaderField: ResumelyClientHeader.name)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: bodyObject)
        return try await send(request)
    }

    private func readRequest(url: URL, token: String?) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: requestTimeout)
        request.setValue(ResumelyClientHeader.value, forHTTPHeaderField: ResumelyClientHeader.name)
        request.httpMethod = "GET"
        if let token {
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("no-cache, no-store", forHTTPHeaderField: "Cache-Control")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    func get<T: Decodable>(endpoint: Endpoint, token: String?) async throws -> T {
        let request = readRequest(url: try url(for: endpoint), token: token)
        return try await send(request, using: token == nil ? session : authenticatedReadSession)
    }

    func getWithQuery<T: Decodable>(endpoint: Endpoint, token: String?) async throws -> T {
        let endpointURL = try url(for: endpoint)
        var components = URLComponents(
            url: endpointURL,
            resolvingAgainstBaseURL: false
        )
        let items = endpoint.queryItems
        if !items.isEmpty { components?.queryItems = items }
        let request = readRequest(url: components?.url ?? endpointURL, token: token)
        return try await send(request, using: token == nil ? session : authenticatedReadSession)
    }

    func getData(endpoint: Endpoint, token: String?) async throws -> Data {
        try await getDataResponse(endpoint: endpoint, token: token).data
    }

    func getDataResponse(endpoint: Endpoint, token: String?) async throws -> HTTPDataResponse {
        let request = readRequest(url: try url(for: endpoint), token: token)
        let readSession = token == nil ? session : authenticatedReadSession
        let (data, response) = try await readSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw APIClientError.invalidResponse }
        if httpResponse.statusCode == 401 { throw APIClientError.unauthorized }
        if httpResponse.statusCode == 402 { throw APIClientError.paymentRequired }
        if !(200...299).contains(httpResponse.statusCode) {
            let message = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw APIClientError.serverError(status: httpResponse.statusCode, message: message)
        }
        return HTTPDataResponse(data: data, statusCode: httpResponse.statusCode)
    }

    func deleteJSON<T: Decodable>(
        endpoint: Endpoint,
        body: [String: Any],
        token: String?
    ) async throws -> T {
        var request = URLRequest(url: try url(for: endpoint))
        request.setValue(ResumelyClientHeader.value, forHTTPHeaderField: ResumelyClientHeader.name)
        request.httpMethod = "DELETE"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        return try await send(request)
    }

    func uploadResume(
        fileURL: URL,
        jobDescription: String? = nil,
        jobDescriptionURL: String? = nil,
        token: String?,
        deferOptimization: Bool = false
    ) async throws -> ResumeUploadResponse {
        try await uploadMultipart(
            endpoint: .uploadResume,
            fileURL: fileURL,
            token: token,
            sessionId: nil,
            fields: [
                "jobDescription": jobDescription,
                "jobDescriptionUrl": jobDescriptionURL,
                "deferOptimization": deferOptimization ? "true" : nil,
            ]
        )
    }

    func runPublicATSCheck(
        resumeURL: URL,
        jobDescription: String?,
        jobDescriptionURL: String?,
        sessionId: String?
    ) async throws -> ATSScoreResult {
        try await uploadMultipart(
            endpoint: .publicATSCheck,
            fileURL: resumeURL,
            token: nil,
            sessionId: sessionId,
            fields: [
                "jobDescription": jobDescription,
                "jobDescriptionUrl": jobDescriptionURL,
            ]
        )
    }

    func runPublicATSCheck(
        resumeId: String,
        jobDescription: String?,
        jobDescriptionURL: String?,
        token: String?,
        sessionId: String?
    ) async throws -> ATSScoreResult {
        try await postMultipartFields(
            endpoint: .publicATSCheck,
            token: token,
            sessionId: sessionId,
            fields: [
                "resume_id": resumeId,
                "jobDescription": jobDescription,
                "jobDescriptionUrl": jobDescriptionURL,
            ]
        )
    }

    private func postMultipartFields<T: Decodable>(
        endpoint: Endpoint,
        token: String?,
        sessionId: String?,
        fields: [String: String?]
    ) async throws -> T {
        try await consentGate.require(endpoint)
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: try url(for: endpoint), timeoutInterval: 120)
        request.setValue(ResumelyClientHeader.value, forHTTPHeaderField: ResumelyClientHeader.name)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let sessionId {
            request.setValue(sessionId, forHTTPHeaderField: "x-session-id")
        }
        request.httpBody = MultipartUploadBodyBuilder.buildFieldsOnly(boundary: boundary, fields: fields)
        return try await send(request, using: longRunningSession ?? Self.uploadSession)
    }

    private func uploadMultipart<T: Decodable>(
        endpoint: Endpoint,
        fileURL: URL,
        token: String?,
        sessionId: String?,
        fields: [String: String?]
    ) async throws -> T {
        try await consentGate.require(endpoint)
        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: try url(for: endpoint), timeoutInterval: 120)
        request.setValue(ResumelyClientHeader.value, forHTTPHeaderField: ResumelyClientHeader.name)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let sessionId {
            request.setValue(sessionId, forHTTPHeaderField: "x-session-id")
        }

        let didAccess = fileURL.startAccessingSecurityScopedResource()
        defer { if didAccess { fileURL.stopAccessingSecurityScopedResource() } }
        let uploadFile = try await Task.detached(priority: .userInitiated) {
            try UploadFilePreflight.loadResumeFile(fileURL)
        }.value

        var uploadFields = fields
        uploadFields["resumeText"] = uploadFile.resumeText
        let body = MultipartUploadBodyBuilder.build(
            boundary: boundary,
            uploadFile: uploadFile,
            fields: uploadFields
        )

        request.httpBody = body
        return try await send(request, using: longRunningSession ?? Self.uploadSession)
    }

    private func send<T: Decodable>(_ request: URLRequest, using urlSession: URLSession? = nil) async throws -> T {
        let activeSession = urlSession ?? session
        logger.info("HTTP start \(request.httpMethod ?? "UNKNOWN") \(request.url?.absoluteString ?? "unknown-url")")
        let (data, response) = try await activeSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            logger.error("HTTP invalid response for \(request.url?.absoluteString ?? "unknown-url")")
            throw APIClientError.invalidResponse
        }
        logger.info("HTTP response status=\(httpResponse.statusCode) bytes=\(data.count)")

        if httpResponse.statusCode == 401 {
            throw APIClientError.unauthorized
        }

        if httpResponse.statusCode == 402 {
            throw APIClientError.paymentRequired
        }

        if !(200...299).contains(httpResponse.statusCode) {
            var message = String(data: data, encoding: .utf8) ?? "Unknown error"
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let errorField = json["error"] as? String {
                message = errorField
            }
            logger.error("HTTP failure status=\(httpResponse.statusCode) message=\(message)")
            throw APIClientError.serverError(status: httpResponse.statusCode, message: message)
        }

        do {
            let decoded = try JSONDecoder().decode(T.self, from: data)
            logger.info("HTTP decode success for \(request.url?.lastPathComponent ?? "unknown-endpoint")")
            return decoded
        } catch {
            logger.error("HTTP decode failure: \(error.localizedDescription)")
            throw error
        }
    }

    private func url(for endpoint: Endpoint) throws -> URL {
        guard let url = URL(string: endpoint.path, relativeTo: baseURL)?.absoluteURL else {
            throw APIClientError.invalidURL(endpoint.path)
        }
        return url
    }
}

enum MultipartUploadBodyBuilder {
    nonisolated static func buildFieldsOnly(
        boundary: String,
        fields: [String: String?]
    ) -> Data {
        var body = Data()
        appendFields(to: &body, boundary: boundary, fields: fields, needsLeadingSeparator: false)
        if !body.isEmpty {
            body.append("\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        return body
    }

    nonisolated static func build(
        boundary: String,
        uploadFile: UploadFileDescriptor,
        fields: [String: String?]
    ) -> Data {
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"resume\"; filename=\"\(uploadFile.filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(uploadFile.mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(uploadFile.data)

        appendFields(to: &body, boundary: boundary, fields: fields, needsLeadingSeparator: true)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        return body
    }

    private nonisolated static func appendFields(
        to body: inout Data,
        boundary: String,
        fields: [String: String?],
        needsLeadingSeparator: Bool
    ) {
        var isFirstField = true
        for (name, value) in fields {
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            if needsLeadingSeparator || !isFirstField {
                body.append("\r\n".data(using: .utf8)!)
            }
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append(value.data(using: .utf8)!)
            isFirstField = false
        }
    }
}
