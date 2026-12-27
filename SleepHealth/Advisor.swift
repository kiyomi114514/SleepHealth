import Foundation
import Observation
import Security
import os

// MARK: - Error Model

enum AdvisorError: Error, Equatable, Sendable, LocalizedError {
    case demoModeDisabled
    case advisorDisabled
    case missingAPIKey
    case invalidAPIKey
    case keychainUnavailable
    case emptyInput
    case inputTooLong
    case networkUnavailable
    case timedOut
    case unauthorized
    case rateLimited
    case redirectBlocked
    case serverError
    case invalidResponse

    var userMessage: String {
        switch self {
        case .demoModeDisabled:
            return "当前为演示模式，已禁用联网与真实密钥，可继续查看本地分析。"
        case .advisorDisabled:
            return "AI 睡眠解读尚未开启，可继续查看本地分析。"
        case .missingAPIKey:
            return "尚未配置 API 密钥，请先在设置中保存密钥，或继续查看本地分析。"
        case .invalidAPIKey:
            return "API 密钥格式无效，请检查后重新输入。"
        case .keychainUnavailable:
            return "无法访问本机钥匙串，请解锁设备后重试。"
        case .emptyInput:
            return "请先确认问题和最少睡眠摘要后再发送。"
        case .inputTooLong:
            return "问题或摘要超出长度限制，请精简后再发送。"
        case .networkUnavailable:
            return "网络连接不可用，已保留本地分析，请稍后重试。"
        case .timedOut:
            return "请求超时，已保留本地分析，请稍后重试。"
        case .unauthorized:
            return "密钥鉴权失败，请检查密钥是否有效，已保留本地分析。"
        case .rateLimited:
            return "请求过于频繁，请稍后再试，已保留本地分析。"
        case .redirectBlocked:
            return "已拦截异常网络跳转，已保留本地分析。"
        case .serverError:
            return "解读服务暂时不可用，已保留本地分析，请稍后重试。"
        case .invalidResponse:
            return "返回内容无法安全解析，已保留本地分析，请稍后重试。"
        }
    }

    var errorDescription: String? {
        userMessage
    }
}

// MARK: - Pure Request Assembly & Response Parsing (Synthetic-Test Friendly)

struct AdvisorHistoryTurn: Equatable, Sendable {
    let question: String
    let answer: String
}

enum AdvisorCodec: Sendable {
    static let endpointURL = URL(string: "https://api.deepseek.com/chat/completions")!
    static let modelID = "deepseek-flash"
    static let maxOutputTokens = 1_000
    static let requestTimeout: TimeInterval = 30
    static let maxAPIKeyLength = 512
    static let maxQuestionLength = 500
    static let maxSummaryLength = 3_000
    static let maxHistoryTurns = 3
    static let maxHistoryAnswerLength = 900
    static let maxResponseBytes = 256 * 1024
    static let maxReplyLength = 4_000

    static let systemPrompt = """
    你是「眠记」的个人睡眠分析顾问，仅使用简体中文回答。
    规则：
    1. 充分结合用户本次提供的结构化睡眠摘要与当前会话上下文进行分析：综合时长、个人目标、入睡与醒来规律、睡眠阶段占比、夜间清醒、零星小睡、7天与30天基线及工作日/周末差异，指出最值得关注的亮点与短板，并给出 2–3 条今晚或本周可直接落地的作息建议。
    2. 严守事实边界：只能依据用户本次提供的统计摘要与上下文作答，不得编造、推测或改写本地统计数据、时长、评分和日期。
    3. 坦诚说明局限：当摘要中缺少睡眠阶段、清醒记录、起止钟点或部分日期缺测时，明确说明依据局限，不将缺失记录视为零睡眠或无夜醒。
    4. 安全底线：不作医学诊断，不提供药物或临床治疗建议；若提及长期严重失眠、打鼾伴呼吸暂停、白天极度嗜睡或其他明显不适，请提醒咨询专业医生。
    5. 排版清晰：直接输出纯文本，不要使用 Markdown 星号加粗（**）或井号标题（###）；可用【结论】、【规律与结构】、【今晚建议】等简短分段，重点明确、不输出多余寒暄。
    """

    struct RequestPayload: Encodable, Equatable, Sendable {
        struct Message: Encodable, Equatable, Sendable {
            let role: String
            let content: String
        }

        struct ThinkingConfig: Encodable, Equatable, Sendable {
            let type: String
        }

        let model: String
        let messages: [Message]
        let stream: Bool
        let maxTokens: Int
        let thinking: ThinkingConfig

        enum CodingKeys: String, CodingKey {
            case model
            case messages
            case stream
            case maxTokens = "max_tokens"
            case thinking
        }
    }

    struct ResponsePayload: Decodable, Sendable {
        struct Choice: Decodable, Sendable {
            struct Message: Decodable, Sendable {
                let role: String?
                let content: String?
            }

            let index: Int?
            let message: Message?
            let finishReason: String?

            enum CodingKeys: String, CodingKey {
                case index
                case message
                case finishReason = "finish_reason"
            }
        }

        let id: String?
        let object: String?
        let model: String?
        let choices: [Choice]?
    }

    static func validateAPIKey(_ rawKey: String) throws(AdvisorError) -> String {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxAPIKeyLength else {
            throw .invalidAPIKey
        }
        let isPrintableASCII = trimmed.unicodeScalars.allSatisfy { scalar in
            scalar.value >= 0x21 && scalar.value <= 0x7E
        }
        guard isPrintableASCII else {
            throw .invalidAPIKey
        }
        return trimmed
    }

    static func makePayload(
        question: String,
        summary: String,
        history: [AdvisorHistoryTurn] = []
    ) throws(AdvisorError) -> RequestPayload {
        let cleanQuestion = try normalizeInput(question, maxLength: maxQuestionLength)
        let cleanSummary = try normalizeInput(summary, maxLength: maxSummaryLength)

        var messages: [RequestPayload.Message] = [
            .init(role: "system", content: systemPrompt),
        ]

        for turn in history.suffix(maxHistoryTurns) {
            let priorQ = sanitizeControlCharacters(in: turn.question)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let priorA = sanitizeControlCharacters(in: turn.answer)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !priorQ.isEmpty, !priorA.isEmpty else { continue }
            messages.append(.init(role: "user", content: String(priorQ.prefix(maxQuestionLength))))
            messages.append(.init(role: "assistant", content: String(priorA.prefix(maxHistoryAnswerLength))))
        }

        let userContent = """
        睡眠统计摘要：
        \(cleanSummary)

        用户问题：
        \(cleanQuestion)
        """
        messages.append(.init(role: "user", content: userContent))

        return RequestPayload(
            model: modelID,
            messages: messages,
            stream: false,
            maxTokens: maxOutputTokens,
            thinking: .init(type: "disabled")
        )
    }

    static func makeURLRequest(
        question: String,
        summary: String,
        history: [AdvisorHistoryTurn] = [],
        apiKey: String
    ) throws(AdvisorError) -> URLRequest {
        guard endpointURL.scheme == "https", endpointURL.host == "api.deepseek.com" else {
            throw .serverError
        }
        let validatedKey = try validateAPIKey(apiKey)
        let payload = try makePayload(question: question, summary: summary, history: history)

        let bodyData: Data
        do {
            bodyData = try JSONEncoder().encode(payload)
        } catch {
            throw .serverError
        }

        var request = URLRequest(
            url: endpointURL,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: requestTimeout
        )
        request.httpMethod = "POST"
        request.httpBody = bodyData
        request.httpShouldHandleCookies = false
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(validatedKey)", forHTTPHeaderField: "Authorization")
        return request
    }

    static func parseResponse(data: Data, response: URLResponse) throws(AdvisorError) -> String {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw .invalidResponse
        }
        if let url = httpResponse.url, url.scheme?.lowercased() != "https" {
            throw .redirectBlocked
        }
        let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type")
        return try parseResponse(
            data: data,
            statusCode: httpResponse.statusCode,
            contentType: contentType
        )
    }

    static func parseResponse(
        data: Data,
        statusCode: Int,
        contentType: String?
    ) throws(AdvisorError) -> String {
        switch statusCode {
        case 200...299:
            break
        case 300...399:
            throw .redirectBlocked
        case 401, 403:
            throw .unauthorized
        case 408, 504:
            throw .timedOut
        case 429:
            throw .rateLimited
        default:
            throw .serverError
        }

        if let contentType, !contentType.lowercased().contains("json") {
            throw .invalidResponse
        }

        guard !data.isEmpty, data.count <= maxResponseBytes else {
            throw .invalidResponse
        }

        let payload: ResponsePayload
        do {
            payload = try JSONDecoder().decode(ResponsePayload.self, from: data)
        } catch {
            throw .invalidResponse
        }

        if let object = payload.object, object != "chat.completion" {
            throw .invalidResponse
        }

        guard let firstChoice = payload.choices?.first,
              let message = firstChoice.message else {
            throw .invalidResponse
        }

        if let role = message.role, role != "assistant" {
            throw .invalidResponse
        }

        if let finishReason = firstChoice.finishReason,
           finishReason != "stop" && finishReason != "length" {
            throw .invalidResponse
        }

        guard let rawContent = message.content else {
            throw .invalidResponse
        }

        let cleaned = sanitizeControlCharacters(in: rawContent)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw .invalidResponse
        }

        if cleaned.count > maxReplyLength {
            return String(cleaned.prefix(maxReplyLength))
        }
        return cleaned
    }

    static func mapTransportError(_ error: Error) -> AdvisorError {
        if let advisorError = error as? AdvisorError {
            return advisorError
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut:
                return .timedOut
            case .httpTooManyRedirects, .redirectToNonExistentLocation:
                return .redirectBlocked
            default:
                return .networkUnavailable
            }
        }
        return .serverError
    }

    private static func normalizeInput(_ raw: String, maxLength: Int) throws(AdvisorError) -> String {
        let cleaned = sanitizeControlCharacters(in: raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw .emptyInput
        }
        guard cleaned.count <= maxLength else {
            throw .inputTooLong
        }
        return cleaned
    }

    private static func sanitizeControlCharacters(in text: String) -> String {
        let normalizedLineEndings = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var result = String.UnicodeScalarView()
        result.reserveCapacity(normalizedLineEndings.unicodeScalars.count)
        for scalar in normalizedLineEndings.unicodeScalars {
            if scalar == "\n" || scalar == "\t" || !CharacterSet.controlCharacters.contains(scalar) {
                result.append(scalar)
            }
        }
        return String(result)
    }
}

// MARK: - Keychain & Transport Abstractions

protocol AdvisorKeyStore: Sendable {
    func exists() -> Bool
    func load() throws(AdvisorError) -> String?
    func save(_ key: String) throws(AdvisorError)
    func delete() throws(AdvisorError)
}

protocol AdvisorTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, URLResponse)
}

struct KeychainAdvisorKeyStore: AdvisorKeyStore {
    private let service: String
    private let account: String

    init(
        service: String = "com.kiyomi114514.SleepHealth.advisor",
        account: String = "deepseek-api-key"
    ) {
        self.service = service
        self.account = account
    }

    func exists() -> Bool {
        var query = baseQuery()
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnAttributes as String] = kCFBooleanTrue as Any
        var ignored: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &ignored) == errSecSuccess
    }

    func load() throws(AdvisorError) -> String? {
        var query = baseQuery()
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = kCFBooleanTrue as Any
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8) else {
            throw .keychainUnavailable
        }
        return key
    }

    func save(_ key: String) throws(AdvisorError) {
        guard let data = key.data(using: .utf8) else {
            throw .invalidAPIKey
        }

        var addQuery = baseQuery()
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess {
            return
        }

        if addStatus == errSecDuplicateItem {
            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            ]
            let updateStatus = SecItemUpdate(
                baseQuery() as CFDictionary,
                attributesToUpdate as CFDictionary
            )
            if updateStatus == errSecSuccess {
                return
            }
        }

        throw .keychainUnavailable
    }

    func delete() throws(AdvisorError) {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw .keychainUnavailable
        }
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
    }
}

private final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

struct DeepSeekHTTPTransport: AdvisorTransport {
    private let timeout: TimeInterval

    init(timeout: TimeInterval = AdvisorCodec.requestTimeout) {
        self.timeout = timeout
    }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        guard request.url?.scheme?.lowercased() == "https",
              request.url?.host?.lowercased() == "api.deepseek.com" else {
            throw AdvisorError.invalidResponse
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout

        let session = URLSession(configuration: configuration)
        defer {
            session.invalidateAndCancel()
        }
        let delegate = NoRedirectSessionDelegate()
        return try await session.data(for: request, delegate: delegate)
    }
}

// MARK: - Advisor State Coordinator

@MainActor
@Observable
final class Advisor {
    private static let enabledPrefKey = "com.kiyomi114514.SleepHealth.advisor.enabled"
    private static let includeClockPrefKey = "com.kiyomi114514.SleepHealth.advisor.includeClock"

    let isDemo: Bool

    @ObservationIgnored
    private var _isEnabled: Bool = false

    @ObservationIgnored
    private var _includeClock: Bool = true

    var enabled: Bool {
        get {
            access(keyPath: \.enabled)
            return isDemo ? false : _isEnabled
        }
        set {
            let resolved = isDemo ? false : newValue
            guard resolved != _isEnabled else {
                if !resolved {
                    cancel()
                }
                return
            }
            withMutation(keyPath: \.enabled) {
                _isEnabled = resolved
            }
            if !isDemo {
                defaults?.set(resolved, forKey: Self.enabledPrefKey)
            }
            if !resolved {
                cancel()
            }
        }
    }

    var includeClock: Bool {
        get {
            access(keyPath: \.includeClock)
            return _includeClock
        }
        set {
            guard newValue != _includeClock else { return }
            withMutation(keyPath: \.includeClock) {
                _includeClock = newValue
            }
            if !isDemo {
                defaults?.set(newValue, forKey: Self.includeClockPrefKey)
            }
        }
    }

    private(set) var hasKey: Bool = false
    private(set) var reply: String?
    private(set) var error: String?
    private(set) var loading: Bool = false

    @ObservationIgnored
    private var requestGeneration: UInt64 = 0

    @ObservationIgnored
    private nonisolated let activeTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

    @ObservationIgnored
    private let keyStore: any AdvisorKeyStore

    @ObservationIgnored
    private let transport: any AdvisorTransport

    @ObservationIgnored
    private let defaults: UserDefaults?

    convenience init(isDemo: Bool) {
        self.init(
            isDemo: isDemo,
            keyStore: KeychainAdvisorKeyStore(),
            transport: DeepSeekHTTPTransport(),
            defaults: isDemo ? nil : .standard
        )
    }

    init(
        isDemo: Bool,
        keyStore: any AdvisorKeyStore,
        transport: any AdvisorTransport,
        defaults: UserDefaults? = nil
    ) {
        self.isDemo = isDemo
        self.keyStore = keyStore
        self.transport = transport
        self.defaults = isDemo ? nil : defaults
        self.hasKey = isDemo ? false : keyStore.exists()
        if !isDemo, let defaults {
            self._isEnabled = defaults.bool(forKey: Self.enabledPrefKey)
            if defaults.object(forKey: Self.includeClockPrefKey) != nil {
                self._includeClock = defaults.bool(forKey: Self.includeClockPrefKey)
            }
        }
    }

    deinit {
        let pending = activeTaskLock.withLock { slot -> Task<Void, Never>? in
            let task = slot
            slot = nil
            return task
        }
        pending?.cancel()
    }

    func saveKey(_ key: String) throws {
        guard !isDemo else {
            throw AdvisorError.demoModeDisabled
        }
        let validated = try AdvisorCodec.validateAPIKey(key)
        cancel()
        try keyStore.save(validated)
        clear()
        hasKey = true
        if error == AdvisorError.missingAPIKey.userMessage
            || error == AdvisorError.invalidAPIKey.userMessage
            || error == AdvisorError.unauthorized.userMessage {
            error = nil
        }
    }

    func deleteKey() throws {
        guard !isDemo else {
            throw AdvisorError.demoModeDisabled
        }
        cancel()
        try keyStore.delete()
        hasKey = false
    }

    func cancel() {
        cancelActiveTask()
    }

    func clear() {
        cancelActiveTask()
        reply = nil
        error = nil
    }

    /// 仅在 UI 展示最少统计摘要并由用户逐次确认发送后调用。
    func send(
        question: String,
        summary: String,
        history: [AdvisorHistoryTurn] = []
    ) {
        cancelActiveTask()

        guard !isDemo else {
            reply = nil
            error = AdvisorError.demoModeDisabled.userMessage
            return
        }

        guard enabled else {
            reply = nil
            error = AdvisorError.advisorDisabled.userMessage
            return
        }

        let storedKey: String
        do {
            guard let loaded = try keyStore.load() else {
                hasKey = false
                reply = nil
                error = AdvisorError.missingAPIKey.userMessage
                return
            }
            hasKey = true
            storedKey = loaded
        } catch let advisorError {
            reply = nil
            error = advisorError.userMessage
            return
        }

        let request: URLRequest
        do {
            request = try AdvisorCodec.makeURLRequest(
                question: question,
                summary: summary,
                history: history,
                apiKey: storedKey
            )
        } catch let advisorError {
            reply = nil
            error = advisorError.userMessage
            return
        }

        reply = nil
        error = nil
        loading = true

        let generation = requestGeneration
        let transport = self.transport

        let task = Task { [weak self] in
            let outcome: Result<String, AdvisorError>
            do {
                try Task.checkCancellation()
                let (data, response) = try await transport.send(request)
                try Task.checkCancellation()
                let parsed = try AdvisorCodec.parseResponse(data: data, response: response)
                outcome = .success(parsed)
            } catch is CancellationError {
                return
            } catch let urlError as URLError where urlError.code == .cancelled {
                return
            } catch {
                if Task.isCancelled {
                    return
                }
                outcome = .failure(AdvisorCodec.mapTransportError(error))
            }

            guard let self else { return }
            self.finishRequest(generation: generation, outcome: outcome)
        }

        activeTaskLock.withLock { slot in
            slot = task
        }
    }

    private func cancelActiveTask() {
        requestGeneration &+= 1
        let previous = activeTaskLock.withLock { slot -> Task<Void, Never>? in
            let task = slot
            slot = nil
            return task
        }
        previous?.cancel()
        loading = false
    }

    private func finishRequest(generation: UInt64, outcome: Result<String, AdvisorError>) {
        guard generation == requestGeneration, !isDemo, enabled else {
            return
        }
        activeTaskLock.withLock { slot in
            slot = nil
        }
        loading = false
        switch outcome {
        case .success(let text):
            reply = text
            error = nil
        case .failure(let failure):
            reply = nil
            error = failure.userMessage
        }
    }
}
