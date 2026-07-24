import SwiftUI
import WidgetKit

struct QuotaEntry: TimelineEntry {
    let date: Date
    let snapshot: QuotaSnapshot?
}

struct QuotaProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuotaEntry {
        QuotaEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping @Sendable (QuotaEntry) -> Void
    ) {
        completion(QuotaEntry(date: .now, snapshot: SharedPersistence.loadSnapshot() ?? .preview))
    }

    func getTimeline(
        in context: Context,
        completion: @escaping @Sendable (Timeline<QuotaEntry>) -> Void
    ) {
        Task {
            let configuration = SharedPersistence.loadConfiguration()
            let snapshot = (try? await QuotaClient().fetch(configuration: configuration))
                ?? SharedPersistence.loadSnapshot()

            if let snapshot {
                SharedPersistence.saveSnapshot(snapshot)
            }

            let entry = QuotaEntry(date: .now, snapshot: snapshot)
            let nextRefresh = Date().addingTimeInterval(15 * 60)
            completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
        }
    }
}

struct CodexMeterWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QuotaEntry

    private var remaining: Int {
        entry.snapshot?.primary?.remainingPercent ?? 0
    }

    private var windowName: String {
        entry.snapshot?.primary?.displayName ?? "额度"
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(remaining), in: 0...100) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
            } currentValueLabel: {
                Text("\(remaining)")
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(tint)
        case .accessoryInline:
            Text("Codex \(windowName)剩余 \(remaining)%")
        default:
            VStack(alignment: .leading, spacing: 2) {
                Label("Codex", systemImage: "chevron.left.forwardslash.chevron.right")
                Text("\(remaining)%")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Text("\(windowName)剩余")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var tint: Color {
        if remaining <= 15 { return .red }
        if remaining <= 35 { return .orange }
        return .green
    }
}

struct CodexMeterWidget: Widget {
    let kind = "CodexMeterWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuotaProvider()) { entry in
            CodexMeterWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Codex 额度")
        .description("快速查看当前 Codex 限额窗口的剩余量。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct CodexMeterWidgetBundle: WidgetBundle {
    var body: some Widget {
        CodexMeterWidget()
    }
}
