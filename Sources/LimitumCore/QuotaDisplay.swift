import Foundation

public struct QuotaDisplay {
    public struct Provider: Identifiable {
        public let name: String
        public let status: QuotaStatus
        public let value: String

        public var id: String { name }

        fileprivate var accessibilityLabel: String {
            if value == "—" { return "\(name) usage unavailable" }
            if value.hasSuffix(" wk") {
                return "\(name) \(value.dropLast(3)) of weekly quota remaining"
            }
            return "\(name) \(value) remaining"
        }
    }

    public let providers: [Provider]

    public init(claude: QuotaStatus, codex: QuotaStatus, at now: Date) {
        providers = [("Claude", claude), ("Codex", codex)].compactMap { name, status in
            guard status.isConfigured else { return nil }
            return Provider(name: name, status: status, value: status.reading?.menuValue(at: now) ?? "—")
        }
    }

    public var menuTitle: String { providers.map { "\($0.name) \($0.value)" }.joined(separator: " · ") }

    public var accessibilityTitle: String { providers.map(\.accessibilityLabel).joined(separator: ", ") }
}
