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
        if let reset = blockedUntil(at: now) { return "↻ " + Self.resetLabel(reset, at: now) }
        // Desktop history omits resets, so a used-up limit there can only show 0%.
        if windows.contains(where: { isExhausted($0, at: now) }) { return "0%" }
        guard let first = windows.first, isCurrent(first, at: now) else { return "—" }
        let suffix = first.durationMinutes == 10_080 ? " wk" : ""
        return first.displayRemaining + suffix
    }

    public func hasCurrentWindow(at now: Date) -> Bool {
        windows.contains { isCurrent($0, at: now) }
    }

    /// When every used-up limit has reset; nil if none is used up or a reset time is unknown.
    public func blockedUntil(at now: Date) -> Date? {
        let resets = windows.filter { isExhausted($0, at: now) }.map(\.resetsAt)
        return resets.contains(nil) ? nil : resets.compactMap { $0 }.max()
    }

    public func nextDisplayChange(after now: Date) -> Date? {
        var changes = windows.map(expiration(of:))
        if let reset = blockedUntil(at: now) {
            // The reset label becomes a countdown a day out, then changes every minute.
            let remaining = reset.timeIntervalSince(now)
            changes.append(remaining > Self.countdownSpan
                ? reset - Self.countdownSpan
                : reset - ((remaining / 60).rounded(.up) - 1) * 60)
        }
        return changes.filter { $0 > now }.min()
    }

    private static let countdownSpan: TimeInterval = 86_400

    private static func resetLabel(_ reset: Date, at now: Date) -> String {
        let remaining = reset.timeIntervalSince(now)
        if remaining > countdownSpan { return reset.formatted(.dateTime.weekday(.abbreviated).hour().minute()) }
        let minutes = Int((remaining / 60).rounded(.up))
        switch (minutes / 60, minutes % 60) {
        case (0, let minutes): return "\(minutes)m"
        case (let hours, 0): return "\(hours)h"
        case (let hours, let minutes): return "\(hours)h \(minutes)m"
        }
    }

    private func isExhausted(_ window: QuotaWindow, at now: Date) -> Bool {
        window.usedPercent >= 100 && isCurrent(window, at: now)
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
