import Foundation

enum MeterConstants {
    static let appGroup = "group.com.example.CodexMeter"
    static let configurationKey = "relay.configuration"
    static let snapshotKey = "quota.snapshot"

    static var bundledConfiguration: RelayConfiguration {
        RelayConfiguration(
            endpoint: Bundle.main.object(forInfoDictionaryKey: "CodexMeterRelayEndpoint") as? String ?? "",
            token: Bundle.main.object(forInfoDictionaryKey: "CodexMeterRelayToken") as? String ?? ""
        )
    }
}

struct RelayConfiguration: Codable, Equatable, Sendable {
    var endpoint: String
    var token: String

    static let empty = RelayConfiguration(endpoint: "", token: "")

    var normalizedEndpoint: URL? {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let value = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        return URL(string: value)
    }
}

struct QuotaWindow: Codable, Equatable, Sendable {
    let usedPercent: Int
    let remainingPercent: Int
    let windowMinutes: Int?
    let resetsAt: Int?

    var resetDate: Date? {
        resetsAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
    }

    var displayName: String {
        switch windowMinutes {
        case 300:
            "5 小时"
        case 1_440:
            "今日"
        case 10_080:
            "本周"
        case let .some(minutes) where minutes % 1_440 == 0:
            "\(minutes / 1_440) 天"
        case let .some(minutes) where minutes % 60 == 0:
            "\(minutes / 60) 小时"
        case let .some(minutes):
            "\(minutes) 分钟"
        case nil:
            "主要额度"
        }
    }
}

struct CreditSnapshot: Codable, Equatable, Sendable {
    let hasCredits: Bool
    let unlimited: Bool
    let balance: String?
}

struct QuotaSnapshot: Codable, Equatable, Sendable {
    let primary: QuotaWindow?
    let secondary: QuotaWindow?
    let credits: CreditSnapshot?
    let planType: String?
    let limitName: String?
    let reached: Bool
    let updatedAt: Int

    var updatedDate: Date {
        Date(timeIntervalSince1970: TimeInterval(updatedAt))
    }

    static let preview = QuotaSnapshot(
        primary: QuotaWindow(
            usedPercent: 28,
            remainingPercent: 72,
            windowMinutes: 300,
            resetsAt: Int(Date().addingTimeInterval(7_200).timeIntervalSince1970)
        ),
        secondary: QuotaWindow(
            usedPercent: 41,
            remainingPercent: 59,
            windowMinutes: 10_080,
            resetsAt: Int(Date().addingTimeInterval(259_200).timeIntervalSince1970)
        ),
        credits: nil,
        planType: "plus",
        limitName: "Codex",
        reached: false,
        updatedAt: Int(Date().timeIntervalSince1970)
    )
}

enum SharedPersistence {
    private static var defaults: UserDefaults {
#if PERSONAL_TEAM
        .standard
#else
        UserDefaults(suiteName: MeterConstants.appGroup) ?? .standard
#endif
    }

    static func loadConfiguration() -> RelayConfiguration {
        if
            let data = defaults.data(forKey: MeterConstants.configurationKey),
            let configuration = try? JSONDecoder().decode(RelayConfiguration.self, from: data),
            configuration.normalizedEndpoint != nil
        {
            return configuration
        }

        let bundled = MeterConstants.bundledConfiguration
        if bundled.normalizedEndpoint != nil {
            saveConfiguration(bundled)
            return bundled
        }
        return .empty
    }

    static func saveConfiguration(_ configuration: RelayConfiguration) {
        guard let data = try? JSONEncoder().encode(configuration) else { return }
        defaults.set(data, forKey: MeterConstants.configurationKey)
    }

    static func loadSnapshot() -> QuotaSnapshot? {
        guard
            let data = defaults.data(forKey: MeterConstants.snapshotKey),
            let snapshot = try? JSONDecoder().decode(QuotaSnapshot.self, from: data)
        else {
            return nil
        }
        return snapshot
    }

    static func saveSnapshot(_ snapshot: QuotaSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: MeterConstants.snapshotKey)
    }
}
