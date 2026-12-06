import Foundation

public struct QuotaDisplay {
    public struct Provider: Identifiable {
        public let name: String
        public let status: QuotaStatus
        public let value: String
        fileprivate let accessibilityLabel: String

        public var id: String { name }

        fileprivate init(name: String, status: QuotaStatus, at now: Date) {
            self.name = name
            self.status = status
            value = status.reading?.menuValue(at: now) ?? "—"
            accessibilityLabel = if let reset = status.reading?.blockedUntil(at: now) {
                "\(name) limit reached, resets \(RelativeDateTimeFormatter().localizedString(for: reset, relativeTo: now))"
            } else if value == "—" {
                "\(name) usage unavailable"
            } else if value.hasSuffix(" wk") {
                "\(name) \(value.dropLast(3)) of weekly quota remaining"
            } else {
                "\(name) \(value) remaining"
            }
        }
    }

    public let providers: [Provider]

    public init(claude: QuotaStatus, codex: QuotaStatus, at now: Date) {
        providers = [("Claude", claude), ("Codex", codex)].compactMap { name, status in
            status.isConfigured ? Provider(name: name, status: status, at: now) : nil
        }
    }

    public var menuTitle: String { providers.map { "\($0.name) \($0.value)" }.joined(separator: " · ") }

    public var accessibilityTitle: String { providers.map(\.accessibilityLabel).joined(separator: ", ") }
}
