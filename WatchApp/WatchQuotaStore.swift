import Combine
import Foundation
import WatchConnectivity
import WidgetKit

@MainActor
final class WatchQuotaStore: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case loaded(QuotaSnapshot)
        case failed(String)
    }

    @Published private(set) var state: State
    @Published private(set) var configuration: RelayConfiguration

    private let client = QuotaClient()
    private let session: WCSession?

    override init() {
        configuration = SharedPersistence.loadConfiguration()
        if let cached = SharedPersistence.loadSnapshot() {
            state = .loaded(cached)
        } else {
            state = .idle
        }
        session = WCSession.isSupported() ? .default : nil
        super.init()
        session?.delegate = self
        session?.activate()
    }

    func refresh() async {
        guard configuration.normalizedEndpoint != nil else {
            state = .failed(QuotaClientError.missingConfiguration.localizedDescription)
            return
        }

        if case .loaded = state {} else {
            state = .loading
        }

        do {
            let snapshot = try await client.fetch(configuration: configuration)
            state = .loaded(snapshot)
            SharedPersistence.saveSnapshot(snapshot)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func refreshLoop() async {
        await refresh()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    private func accept(configuration value: RelayConfiguration) {
        configuration = value
        SharedPersistence.saveConfiguration(value)
        Task { await refresh() }
    }
}

extension WatchQuotaStore: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else { return }
        let context = session.receivedApplicationContext
        guard let endpoint = context["endpoint"] as? String else { return }
        let configuration = RelayConfiguration(
            endpoint: endpoint,
            token: context["token"] as? String ?? ""
        )
        Task { @MainActor [weak self] in
            self?.accept(configuration: configuration)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        guard let endpoint = applicationContext["endpoint"] as? String else { return }
        let configuration = RelayConfiguration(
            endpoint: endpoint,
            token: applicationContext["token"] as? String ?? ""
        )
        Task { @MainActor [weak self] in
            self?.accept(configuration: configuration)
        }
    }
}
