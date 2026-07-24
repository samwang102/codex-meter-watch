import SwiftUI

@main
struct CodexMeterWatchApp: App {
    @StateObject private var store = WatchQuotaStore()

    var body: some Scene {
        WindowGroup {
            QuotaDashboardView()
                .environmentObject(store)
        }
    }
}
