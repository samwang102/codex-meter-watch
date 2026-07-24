import SwiftUI

struct PhoneSettingsView: View {
    @EnvironmentObject private var settings: PhoneSettingsStore
    @State private var isTesting = false
    @State private var testResult: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("http://192.168.1.10:8787", text: $settings.endpoint)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    SecureField("中继令牌", text: $settings.token)
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Mac 中继")
                } footer: {
                    Text("运行 relay/codex_meter_relay.py 后，将终端显示的地址和令牌填到这里。")
                }

                Section {
                    Button("保存并同步到 Apple Watch") {
                        settings.saveAndSync()
                    }
                    Button(isTesting ? "测试中…" : "测试连接") {
                        Task { await testConnection() }
                    }
                    .disabled(isTesting)

                    Text(testResult ?? settings.status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("工作方式") {
                    Label("只读取 Codex 限额，不读取代码和对话", systemImage: "lock.shield")
                    Label("令牌只用于保护你 Mac 上的本地中继", systemImage: "key")
                    Label("手表前台每 60 秒自动刷新", systemImage: "arrow.clockwise")
                }
            }
            .navigationTitle("Codex Meter")
        }
    }

    @MainActor
    private func testConnection() async {
        isTesting = true
        defer { isTesting = false }
        do {
            let snapshot = try await QuotaClient().fetch(
                configuration: RelayConfiguration(endpoint: settings.endpoint, token: settings.token)
            )
            let label = snapshot.primary?.displayName ?? "主要额度"
            testResult = "连接成功：\(label)剩余 \(snapshot.primary?.remainingPercent ?? 0)%"
        } catch {
            testResult = error.localizedDescription
        }
    }
}
