import Foundation

public struct CodexUsage: Sendable {
    private let executable: URL?
    private let timeout: Duration

    public init(
        executable: URL? = CodexUsage.findExecutable(),
        timeout: Duration = .seconds(8)
    ) {
        self.executable = executable
        self.timeout = timeout
    }

    public func read() -> QuotaResult {
        guard let executable else { return .notConfigured("Install the Codex CLI and sign in with ChatGPT.") }

        var signedIn = false
        do {
            let connection = try LineProcess(
                executable: executable, arguments: ["app-server", "--listen", "stdio://"], timeout: timeout
            )
            let _: Initialized = try connection.request("initialize", id: 1, params: [
                "clientInfo": ["name": "limitum", "title": "Limitum", "version": "0.1.0"]
            ])
            try connection.send(["method": "initialized"])

            let account: AccountResponse = try connection.request("account/read", id: 2, params: [
                "refreshToken": false
            ])
            guard let kind = account.account?.type, AccountResponse.chatGPTTypes.contains(kind) else {
                return .notConfigured("Sign in to the Codex CLI with ChatGPT.")
            }

            signedIn = true
            let result: LimitsResponse = try connection.request("account/rateLimits/read", id: 3)
            guard let bucket = result.rateLimitsByLimitId?["codex"] ?? result.rateLimits,
                  bucket.limitId == nil || bucket.limitId == "codex" else {
                return .unavailable("Codex returned no subscription limits.")
            }

            let now = Date()
            let windows = [bucket.primary, bucket.secondary]
                .compactMap { $0?.window(at: now) }
            guard !windows.isEmpty else { return .unavailable("Codex returned no active quota windows.") }
            return .reading(QuotaReading(source: .codex, observedAt: now, windows: windows))
        } catch {
            return .failed("Couldn’t refresh Codex. Check the CLI sign-in and connection.", configured: signedIn)
        }
    }

    public static func findExecutable() -> URL? {
        CommandLineTool.find("codex")
    }
}

private struct Initialized: Decodable {}

private struct AccountResponse: Decodable {
    static let chatGPTTypes: Set<String> = ["chatgpt", "chatgptAuthTokens"]

    let account: Account?
    struct Account: Decodable { let type: String }
}

private struct LimitsResponse: Decodable {
    let rateLimits: Bucket?
    let rateLimitsByLimitId: [String: Bucket]?

    struct Bucket: Decodable {
        let limitId: String?
        let primary: Window?
        let secondary: Window?
    }

    struct Window: Decodable {
        let usedPercent: Double
        let windowDurationMins: Int?
        let resetsAt: Double?

        func window(at now: Date) -> QuotaWindow? {
            guard let windowDurationMins else { return nil }
            let reset = resetsAt.map { Date(timeIntervalSince1970: $0) }
            // An expired window never masquerades as a new full allowance.
            if let reset, reset <= now { return nil }
            return QuotaWindow(usedPercent: usedPercent, resetsAt: reset, durationMinutes: windowDurationMins)
        }
    }
}

private extension LineProcess {
    func request<Result: Decodable>(
        _ method: String, id: Int, params: [String: Any]? = nil
    ) throws -> Result {
        var message: [String: Any] = ["method": method, "id": id]
        message["params"] = params
        try send(message)

        while true {
            let line = try nextLine()
            guard let envelope = try JSONSerialization.jsonObject(with: line) as? [String: Any],
                  envelope["id"] as? Int == id else { continue }
            guard let result = envelope["result"], JSONSerialization.isValidJSONObject(result) else {
                throw CodexResponseError.invalidResponse
            }
            return try JSONDecoder().decode(Result.self, from: JSONSerialization.data(withJSONObject: result))
        }
    }
}

private enum CodexResponseError: Error {
    case invalidResponse
}
