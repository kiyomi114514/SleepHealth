import Foundation
import os

private struct Fail: Error, CustomStringConvertible { let description: String }
private func check(_ ok: Bool, _ msg: String) throws { if !ok { throw Fail(description: msg) } }
private func checkErr<T>(_ want: AdvisorError, _ msg: String, _ body: () throws -> T) throws {
    do { _ = try body(); throw Fail(description: "\(msg): expected \(want)") }
    catch let err as AdvisorError { try check(err == want, "\(msg): got \(err)") }
}
private func http(_ code: Int, url: URL = AdvisorCodec.endpointURL) -> HTTPURLResponse {
    HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
}

private final class MemKeyStore: AdvisorKeyStore {
    private let box: OSAllocatedUnfairLock<String?>
    init(_ key: String? = nil) { box = .init(initialState: key) }
    func exists() -> Bool { box.withLock { $0 != nil } }
    func load() throws(AdvisorError) -> String? { box.withLock { $0 } }
    func save(_ key: String) throws(AdvisorError) { box.withLock { $0 = key } }
    func delete() throws(AdvisorError) { box.withLock { $0 = nil } }
}

private final class StubTransport: AdvisorTransport {
    private let counter = OSAllocatedUnfairLock(initialState: 0)
    private let handler: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    init(_ handler: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse)) { self.handler = handler }
    var calls: Int { counter.withLock { $0 } }
    func send(_ r: URLRequest) async throws -> (Data, URLResponse) { counter.withLock { $0 += 1 }; return try await handler(r) }
}

@MainActor private func runSend(_ h: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse)) async throws -> (Advisor, Int) {
    let tx = StubTransport(h)
    let advisor = Advisor(isDemo: false, keyStore: MemKeyStore("sk-synthetic-test"), transport: tx)
    advisor.enabled = true; advisor.send(question: "昨晚睡眠如何？", summary: "主睡眠 7h30m，23:10-06:40")
    for _ in 0..<200 where advisor.loading { try? await Task.sleep(nanoseconds: 5_000_000) }
    try check(!advisor.loading, "send did not finish")
    return (advisor, tx.calls)
}

@main enum AdvisorChecks {
    @MainActor static func main() async throws {
        // 1. 编解码
        let req = try AdvisorCodec.makeURLRequest(question: " 作息如何？\u{0007} ", summary: "7h30m\r\n较稳", apiKey: " sk-synthetic-test ")
        try check(req.url == AdvisorCodec.endpointURL && req.httpMethod == "POST" && !req.httpShouldHandleCookies && req.timeoutInterval == AdvisorCodec.requestTimeout, "req meta")
        try check(req.value(forHTTPHeaderField: "Authorization") == "Bearer sk-synthetic-test", "req auth")
        let body = try JSONSerialization.jsonObject(with: req.httpBody ?? Data()) as? [String: Any]
        let msgs = body?["messages"] as? [[String: String]]
        try check(body?["model"] as? String == "deepseek-flash" && body?["stream"] as? Bool == false && body?["max_tokens"] as? Int == AdvisorCodec.maxOutputTokens && (body?["thinking"] as? [String: String])?["type"] == "disabled", "req body")
        try check(msgs?.count == 2 && msgs?[0]["role"] == "system" && (msgs?[1]["content"] ?? "").contains("7h30m\n较稳") && !(msgs?[1]["content"] ?? "").contains("\u{0007}"), "req msgs")
        // 1b. 多轮历史上下文截断与清洗
        let history = [
            AdvisorHistoryTurn(question: "问题1", answer: "回答1"),
            AdvisorHistoryTurn(question: "问题2\u{0007}", answer: "回答2"),
            AdvisorHistoryTurn(question: "问题3", answer: "回答3"),
            AdvisorHistoryTurn(question: "问题4", answer: "回答4"),
        ]
        let multiReq = try AdvisorCodec.makeURLRequest(question: "继续追问", summary: "摘要内容", history: history, apiKey: "sk-synthetic-test")
        let multiBody = try JSONSerialization.jsonObject(with: multiReq.httpBody ?? Data()) as? [String: Any]
        let multiMsgs = multiBody?["messages"] as? [[String: String]]
        try check(multiMsgs?.count == 1 + AdvisorCodec.maxHistoryTurns * 2 + 1, "multi history cap")
        try check(multiMsgs?[1]["content"] == "问题2" && multiMsgs?[6]["content"] == "回答4", "multi history order & sanitize")
        try check((multiMsgs?[7]["content"] ?? "").contains("继续追问"), "multi current question")
        let okJSON = Data(#"{"object":"chat.completion","choices":[{"message":{"role":"assistant","content":" 规律\u0007\r\n继续保持 "},"finish_reason":"stop"}]}"#.utf8)
        let (okAdv, okCalls) = try await runSend { _ in (okJSON, http(200)) }
        try check(okCalls == 1 && okAdv.reply == "规律\n继续保持" && okAdv.error == nil, "decode ok")
        // 2. 超时
        for code in [408, 504] { try checkErr(.timedOut, "\(code)") { try AdvisorCodec.parseResponse(data: Data(), response: http(code)) } }
        let (toAdv, toCalls) = try await runSend { _ in throw URLError(.timedOut) }
        try check(toCalls == 1 && toAdv.reply == nil && toAdv.error == AdvisorError.timedOut.userMessage, "timeout")
        // 3. 空回复
        let blankJSON = Data(#"{"object":"chat.completion","choices":[{"message":{"role":"assistant","content":" \n\t\u0007 "},"finish_reason":"stop"}]}"#.utf8)
        for data in [Data(), Data(#"{"choices":[]}"#.utf8)] { try checkErr(.invalidResponse, "empty") { try AdvisorCodec.parseResponse(data: data, response: http(200)) } }
        let (emptyAdv, _) = try await runSend { _ in (blankJSON, http(200)) }
        try check(emptyAdv.reply == nil && emptyAdv.error == AdvisorError.invalidResponse.userMessage, "empty reply")
        // 4. 禁止重定向 & 5. 401
        try checkErr(.redirectBlocked, "non-https") { try AdvisorCodec.parseResponse(data: okJSON, response: http(200, url: URL(string: "http://api.deepseek.com/chat/completions")!)) }
        try check(AdvisorCodec.mapTransportError(URLError(.httpTooManyRedirects)) == .redirectBlocked, "redirect err")
        let (redirAdv, _) = try await runSend { _ in (Data(), http(302)) }
        try check(redirAdv.reply == nil && redirAdv.error == AdvisorError.redirectBlocked.userMessage, "302")
        let (unauthAdv, _) = try await runSend { _ in (Data(), http(401)) }
        try check(unauthAdv.reply == nil && unauthAdv.error == AdvisorError.unauthorized.userMessage, "401")
        // 6. 模拟模式无发送
        let demoTx = StubTransport { _ in (okJSON, http(200)) }
        let demo = Advisor(isDemo: true, keyStore: MemKeyStore("sk-synthetic-test"), transport: demoTx)
        try checkErr(.demoModeDisabled, "demo save") { try demo.saveKey("sk-synthetic-test") }
        try checkErr(.demoModeDisabled, "demo del") { try demo.deleteKey() }
        demo.enabled = true; demo.send(question: "昨晚如何？", summary: "主睡眠 7h")
        await Task.yield()
        try check(!demo.enabled && !demo.hasKey && !demo.loading && demo.reply == nil && demo.error == AdvisorError.demoModeDisabled.userMessage && demoTx.calls == 0, "demo")
        print("AdvisorChecks: all passed")
    }
}
