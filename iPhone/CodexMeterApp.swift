import SwiftUI

@main
struct CodexMeterApp: App {
    @StateObject private var settings = PhoneSettingsStore()

    var body: some Scene {
        WindowGroup {
            PhoneSettingsView()
                .environmentObject(settings)
        }
    }
}
