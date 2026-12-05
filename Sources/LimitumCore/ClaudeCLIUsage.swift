import Foundation

struct ClaudeCLIUsage: Sendable {
    let executable: URL
    let timeout: Duration

    func read(at now: Date) -> QuotaResult {
        do {
            let connection = try LineProcess(
                executable: executable,
                arguments: [
                    "--print", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                    "--safe-mode", "--no-session-persistence", "--setting-sources", "",
                    "--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#
                ],
                timeout: timeout,
                directory: FileManager.default.temporaryDirectory
            )
            // This control request fetches quota without starting a user turn.
            try connection.send([
                "type": "control_request",
                "request_id": "limitum-usage",
                "request": ["subtype": "get_usage", "skip_behaviors": true]
            ])
            try connection.finishSending()

            let decoder = JSONDecoder()
            while true {
                let response = try decoder.decode(Response.self, from: connection.nextLine())
                guard response.type == "control_response",
                      let control = response.response, control.requestID == "limitum-usage" else { continue }
                guard control.subtype == "success", let usage = control.response else { return .failed(message) }
                guard usage.hasSubscription else {
                    return .notConfigured("Sign in to the Claude CLI with a Claude subscription.")
                }
                let windows = usage.windows(at: now)
                guard !windows.isEmpty else {
                    return .unavailable("Claude Code returned no current subscription limits.")
                }
                return .reading(QuotaReading(source: .claudeCode, observedAt: now, windows: windows))
            }
        } catch {
            return .failed(message)
        }
    }

    private var message: String { "Couldn’t refresh Claude Code. Check your sign-in and connection." }
}

private struct Response: Decodable {
    let type: String
    let response: Control?

    struct Control: Decodable {
        let requestID: String
        let subtype: String
        let response: Usage?

        enum CodingKeys: String, CodingKey {
            case requestID = "request_id"
            case subtype, response
        }
    }

    struct Usage: Decodable {
        let subscriptionType: String?
        let rateLimitsAvailable: Bool?
        let rateLimits: Limits?

        enum CodingKeys: String, CodingKey {
            case subscriptionType = "subscription_type"
            case rateLimitsAvailable = "rate_limits_available"
            case rateLimits = "rate_limits"
        }

        var hasSubscription: Bool {
            rateLimitsAvailable == true || subscriptionType?.isEmpty == false
        }

        func windows(at now: Date) -> [QuotaWindow] {
            guard let rateLimits else { return [] }
            return [
                rateLimits.session?.window(minutes: 300, now: now)
                    ?? rateLimits.limits?.first(where: { $0.kind == "session" })?.window(minutes: 300, now: now),
                rateLimits.weekly?.window(minutes: 10_080, now: now)
                    ?? rateLimits.limits?.first(where: { $0.kind == "weekly" })?.window(minutes: 10_080, now: now)
            ].compactMap { $0 }
        }
    }

    struct Limits: Decodable {
        let session: Window?
        let weekly: Window?
        let limits: [Window]?

        enum CodingKeys: String, CodingKey {
            case session = "five_hour"
            case weekly = "seven_day"
            case limits
        }
    }

    struct Window: Decodable {
        let kind: String?
        let used: Double?
        let utilization: Double?
        let statusLineUsed: Double?
        let reset: Reset?

        enum CodingKeys: String, CodingKey {
            case kind, utilization
            case used = "percent"
            case statusLineUsed = "used_percentage"
            case reset = "resets_at"
        }

        func window(minutes: Int, now: Date) -> QuotaWindow? {
            guard let percent = utilization ?? used ?? statusLineUsed else { return nil }
            if let resetsAt = reset?.date, resetsAt <= now { return nil }
            return QuotaWindow(usedPercent: percent, resetsAt: reset?.date, durationMinutes: minutes)
        }
    }

    struct Reset: Decodable {
        let date: Date?

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let seconds = try? value.decode(Double.self) {
                date = Date(timeIntervalSince1970: seconds)
            } else if let text = try? value.decode(String.self) {
                date = (try? Date(text, strategy: .iso8601)) ?? (try? Date(
                    text, strategy: .iso8601.time(includingFractionalSeconds: true)
                ))
            } else {
                date = nil
            }
        }
    }
}
