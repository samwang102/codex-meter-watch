import SwiftUI

struct QuotaDashboardView: View {
    @EnvironmentObject private var store: WatchQuotaStore

    var body: some View {
        Group {
            switch store.state {
            case .idle, .loading:
                ProgressView("正在读取额度")
            case let .failed(message):
                ContentUnavailableView {
                    Label("暂时无法刷新", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("重试") {
                        Task { await store.refresh() }
                    }
                }
            case let .loaded(snapshot):
                QuotaContent(snapshot: snapshot)
            }
        }
        .task {
            await store.refreshLoop()
        }
    }
}

private struct QuotaContent: View {
    @EnvironmentObject private var store: WatchQuotaStore
    let snapshot: QuotaSnapshot

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                GaugeRing(window: snapshot.primary)

                if let secondary = snapshot.secondary {
                    VStack(spacing: 4) {
                        HStack {
                            Label(secondary.displayName, systemImage: "calendar")
                            Spacer()
                            Text("\(secondary.remainingPercent)%")
                                .monospacedDigit()
                        }
                        .font(.caption)

                        ProgressView(value: Double(secondary.remainingPercent), total: 100)
                            .tint(tint(for: secondary.remainingPercent))

                        if let reset = secondary.resetDate {
                            Text("重置 \(reset, style: .relative)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(9)
                    .background(.thinMaterial, in: .rect(cornerRadius: 12))
                }

                HStack {
                    Text(snapshot.planType?.uppercased() ?? "CODEX")
                    Spacer()
                    Text(snapshot.updatedDate, style: .time)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
        }
        .refreshable {
            await store.refresh()
        }
    }

    private func tint(for remaining: Int) -> Color {
        if remaining <= 15 { return .red }
        if remaining <= 35 { return .orange }
        return .green
    }
}

private struct GaugeRing: View {
    let window: QuotaWindow?

    var remaining: Int { window?.remainingPercent ?? 0 }

    var body: some View {
        Gauge(value: Double(remaining), in: 0...100) {
            Text(window?.displayName ?? "额度")
        } currentValueLabel: {
            VStack(spacing: -2) {
                Text("\(remaining)%")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Text("剩余")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } minimumValueLabel: {
            Image(systemName: "0.circle")
        } maximumValueLabel: {
            Image(systemName: "bolt.fill")
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(gradient)
        .frame(height: 112)
        .accessibilityLabel("\(window?.displayName ?? "主要") Codex 额度剩余 \(remaining)%")
    }

    private var gradient: Gradient {
        switch remaining {
        case ...15: Gradient(colors: [.red, .orange])
        case ...35: Gradient(colors: [.orange, .yellow])
        default: Gradient(colors: [.mint, .green])
        }
    }
}

#Preview {
    QuotaContent(snapshot: .preview)
}
