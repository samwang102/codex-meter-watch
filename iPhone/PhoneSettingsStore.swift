import Combine
import Foundation
import WatchConnectivity

@MainActor
final class PhoneSettingsStore: NSObject, ObservableObject {
    @Published var endpoint: String
    @Published var token: String
    @Published private(set) var status = "尚未同步"

    private let session: WCSession?

    override init() {
        let saved = Self.loadPhoneConfiguration()
        endpoint = saved.endpoint
        token = saved.token
        session = WCSession.isSupported() ? .default : nil
        super.init()
        session?.delegate = self
        session?.activate()
    }

    func saveAndSync() {
        let configuration = RelayConfiguration(endpoint: endpoint, token: token)
        Self.savePhoneConfiguration(configuration)

        guard let session else {
            status = "此设备不支持 Apple Watch 同步"
            return
        }

        do {
            try session.updateApplicationContext([
                "endpoint": configuration.endpoint,
                "token": configuration.token,
            ])
            status = "已同步；请在手表打开 App 刷新"
        } catch {
            status = "同步失败：\(error.localizedDescription)"
        }
    }

    private static func loadPhoneConfiguration() -> RelayConfiguration {
        if
            let data = UserDefaults.standard.data(forKey: MeterConstants.configurationKey),
            let value = try? JSONDecoder().decode(RelayConfiguration.self, from: data),
            value.normalizedEndpoint != nil
        {
            return value
        }

        let bundled = MeterConstants.bundledConfiguration
        if bundled.normalizedEndpoint != nil {
            savePhoneConfiguration(bundled)
            return bundled
        }
        return .empty
    }

    private static func savePhoneConfiguration(_ configuration: RelayConfiguration) {
        guard let data = try? JSONEncoder().encode(configuration) else { return }
        UserDefaults.standard.set(data, forKey: MeterConstants.configurationKey)
    }
}

extension PhoneSettingsStore: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor in
            if let error {
                status = "配对连接失败：\(error.localizedDescription)"
            } else if activationState == .activated {
                saveAndSync()
            }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
