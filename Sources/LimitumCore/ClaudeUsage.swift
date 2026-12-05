import Foundation

public struct ClaudeUsage: Sendable {
    private let snapshotURL: URL
    private let desktopHistoryURL: URL
    private let cli: ClaudeCLIUsage?

    public init(home: URL = .homeDirectory, executable: URL? = ClaudeUsage.findExecutable()) {
        let support = home.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        snapshotURL = support.appending(path: "Limitum/claude-quota.json")
        desktopHistoryURL = support.appending(path: "Claude/plan-usage-history.json")
        cli = executable.map { ClaudeCLIUsage(executable: $0, timeout: .seconds(8)) }
    }

    public static func findExecutable() -> URL? { CommandLineTool.find("claude") }

    /// Accepts only the small subset of the official status-line payload needed for the meter.
    @discardableResult
    public func captureStatusLine(_ data: Data, at now: Date = .now) throws -> Bool {
        let payload = try JSONDecoder().decode(StatusLine.self, from: data)
        let windows = [
            payload.limits?.session?.window(minutes: 300, now: now),
            payload.limits?.weekly?.window(minutes: 10_080, now: now)
        ].compactMap { $0 }
        guard !windows.isEmpty else { return false }

        let reading = QuotaReading(source: .claudeCode, observedAt: now, windows: windows)
        try FileManager.default.createDirectory(
            at: snapshotURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try JSONEncoder().encode(reading).write(to: snapshotURL, options: .atomic)
        return true
    }

    public func read(at now: Date = .now) -> QuotaResult {
        let live = cli?.read(at: now)
        if let live, case .reading = live { return live }

        // Compare whole observations so the two displayed windows always come from one source.
        let observations = [loadSnapshot(), loadDesktopHistory(at: now)].compactMap { $0 }
        let readable = observations.filter { $0.observedAt <= now.addingTimeInterval(60) }
        if let latest = readable.max(by: { $0.observedAt < $1.observedAt }) {
            return .reading(latest)
        }
        return live ?? .notConfigured("Install Claude Code or open Usage in Claude Desktop.")
    }

    private func loadSnapshot() -> QuotaReading? {
        guard let data = try? readFile(snapshotURL, limit: 16_384),
              let reading = try? JSONDecoder().decode(QuotaReading.self, from: data),
              reading.source == .claudeCode else { return nil }

        // Revalidate the local snapshot before it can reach display code.
        let windows = reading.windows.compactMap { window -> QuotaWindow? in
            guard let reset = window.resetsAt, reset > reading.observedAt else { return nil }
            return QuotaWindow(
                usedPercent: window.usedPercent, resetsAt: reset, durationMinutes: window.durationMinutes
            )
        }
        guard !windows.isEmpty else { return nil }
        return QuotaReading(source: .claudeCode, observedAt: reading.observedAt, windows: windows)
    }

    private func loadDesktopHistory(at now: Date) -> QuotaReading? {
        guard let data = try? readFile(desktopHistoryURL, limit: 4 * 1_024 * 1_024),
              let history = try? JSONDecoder().decode(DesktopHistory.self, from: data),
              [1, 2].contains(history.version),
              let sample = history.samples.max(by: { ($0.timestamp ?? 0) < ($1.timestamp ?? 0) }),
              let timestamp = sample.timestamp,
              timestamp > 0,
              let organization = sample.organization, !organization.isEmpty,
              let usage = sample.usage else { return nil }

        let observedAt = Date(timeIntervalSince1970: timestamp / 1_000)
        guard observedAt <= now.addingTimeInterval(60) else { return nil }
        let windows = [
            usage.session.flatMap { QuotaWindow(usedPercent: $0, resetsAt: nil, durationMinutes: 300) },
            usage.weekly.flatMap { QuotaWindow(usedPercent: $0, resetsAt: nil, durationMinutes: 10_080) }
        ].compactMap { $0 }
        guard !windows.isEmpty else { return nil }
        return QuotaReading(source: .claudeDesktop, observedAt: observedAt, windows: windows)
    }

    private func readFile(_ url: URL, limit: Int) throws -> Data? {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let bytes = try file.read(upToCount: limit + 1), bytes.count <= limit else { return nil }
        return bytes
    }
}

private struct StatusLine: Decodable {
    let limits: Limits?

    enum CodingKeys: String, CodingKey { case limits = "rate_limits" }

    struct Limits: Decodable {
        let session: Window?
        let weekly: Window?

        enum CodingKeys: String, CodingKey {
            case session = "five_hour"
            case weekly = "seven_day"
        }
    }

    struct Window: Decodable {
        let used: Double
        let reset: Double

        enum CodingKeys: String, CodingKey {
            case used = "used_percentage"
            case reset = "resets_at"
        }

        func window(minutes: Int, now: Date) -> QuotaWindow? {
            let resetsAt = Date(timeIntervalSince1970: reset)
            guard resetsAt > now else { return nil }
            return QuotaWindow(usedPercent: used, resetsAt: resetsAt, durationMinutes: minutes)
        }
    }
}

// Desktop's local history schema is undocumented. Limitum only reads these fields.
private struct DesktopHistory: Decodable {
    let version: Int
    let samples: [Sample]

    struct Sample: Decodable {
        let timestamp: Double?
        let organization: String?
        let usage: Usage?

        enum CodingKeys: String, CodingKey {
            case timestamp = "t"
            case organization = "org"
            case usage = "u"
        }
    }

    struct Usage: Decodable {
        let session: Double?
        let weekly: Double?

        enum CodingKeys: String, CodingKey {
            case session = "fh"
            case weekly = "sd"
        }
    }
}
