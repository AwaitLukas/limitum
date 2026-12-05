import Foundation

public enum QuotaSource: String, Sendable, Codable {
    case claudeCode = "Claude Code"
    case claudeDesktop = "Claude Desktop"
    case codex = "Codex App Server"
}

public struct QuotaWindow: Sendable, Codable, Equatable {
    public let usedPercent: Double
    public let resetsAt: Date?
    public let durationMinutes: Int

    public init?(usedPercent: Double, resetsAt: Date?, durationMinutes: Int) {
        guard usedPercent.isFinite, usedPercent >= 0, durationMinutes > 0 else { return nil }
        self.usedPercent = min(usedPercent, 100)
        self.resetsAt = resetsAt
        self.durationMinutes = durationMinutes
    }

    public var remainingPercent: Int {
        Int((100 - usedPercent).rounded(.down))
    }

    public var displayRemaining: String {
        if remainingPercent == 0 && usedPercent < 100 { return "<1%" }
        return "\(remainingPercent)%"
    }

    public var title: String {
        switch durationMinutes {
        case 300: "5-hour limit"
        case 10_080: "Weekly limit"
        case let minutes where minutes.isMultiple(of: 60): "\(minutes / 60)-hour limit"
        default: "\(durationMinutes)-minute limit"
        }
    }
}

public struct QuotaReading: Sendable, Codable, Equatable {
    public let source: QuotaSource
    public let observedAt: Date
    public let windows: [QuotaWindow]

    public init(source: QuotaSource, observedAt: Date, windows: [QuotaWindow]) {
        self.source = source
        self.observedAt = observedAt
        self.windows = windows.sorted { $0.durationMinutes < $1.durationMinutes }
    }

    public func isCurrent(_ window: QuotaWindow, at now: Date) -> Bool {
        // Desktop history can omit resets. Stop displaying its number after 30 minutes.
        now < expiration(of: window)
    }

    public func menuValue(at now: Date) -> String {
        guard let first = windows.first, isCurrent(first, at: now) else { return "—" }
        let suffix = first.durationMinutes == 10_080 ? " wk" : ""
        return first.displayRemaining + suffix
    }

    public func hasCurrentWindow(at now: Date) -> Bool {
        windows.contains { isCurrent($0, at: now) }
    }

    public func nextDisplayChange(after now: Date) -> Date? {
        windows.map(expiration(of:)).filter { $0 > now }.min()
    }

    private func expiration(of window: QuotaWindow) -> Date {
        window.resetsAt ?? (observedAt + 30 * 60)
    }
}

public enum QuotaResult: Sendable {
    case reading(QuotaReading)
    case notConfigured(String)
    case unavailable(String)
    case failed(String, configured: Bool = false)
}

public struct QuotaStatus: Sendable {
    public private(set) var reading: QuotaReading?
    public private(set) var message: String?
    public private(set) var isConfigured = false

    public init() {}

    public mutating func apply(_ result: QuotaResult) {
        switch result {
        case .reading(let reading):
            self.reading = reading
            message = nil
            isConfigured = true
        case .notConfigured(let reason):
            reading = nil
            message = reason
            isConfigured = false
        case .unavailable(let reason):
            reading = nil
            message = reason
            isConfigured = true
        case .failed(let reason, let configured):
            message = reason
            isConfigured = isConfigured || configured
        }
    }
}
