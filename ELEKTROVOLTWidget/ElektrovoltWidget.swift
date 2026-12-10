import WidgetKit
import SwiftUI
import AppIntents

enum WidgetModule: String, AppEnum {
    case both, home, work
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Lista zadań"
    static var caseDisplayRepresentations: [WidgetModule: DisplayRepresentation] = [
        .both: "Dom i Praca", .home: "Dom", .work: "Praca"
    ]
    var workspaces: [Workspace] {
        switch self {
        case .both: return [.home, .work]
        case .home: return [.home]
        case .work: return [.work]
        }
    }
}
struct ModuleConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Zadania"
    static var description = IntentDescription("Niewykonane zadania z Domu i Pracy.")
    @Parameter(title: "Widoczne zadania", default: WidgetModule.both) var module: WidgetModule
    @Parameter(title: "Kod połączenia (z Ustawień aplikacji)") var connectionCode: String?
}
struct ElektrovoltEntry: TimelineEntry {
    let date: Date
    let module: WidgetModule
    let snapshot: WidgetSnapshot?
    var message: String? = nil
}
struct ElektrovoltProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ElektrovoltEntry {
        ElektrovoltEntry(date: Date(), module: .both, snapshot: nil)
    }
    func snapshot(for configuration: ModuleConfiguration, in context: Context) async -> ElektrovoltEntry {
        let result = await WidgetCloudSource.load(code: configuration.connectionCode)
        return ElektrovoltEntry(date: Date(), module: configuration.module, snapshot: result.snapshot, message: result.message)
    }
    func timeline(for configuration: ModuleConfiguration, in context: Context) async -> Timeline<ElektrovoltEntry> {
        let now = Date()
        let result = await WidgetCloudSource.load(code: configuration.connectionCode)
        let entry = ElektrovoltEntry(date: now, module: configuration.module, snapshot: result.snapshot, message: result.message)
        return Timeline(entries: [entry], policy: .after(now.addingTimeInterval(15 * 60)))
    }
}
struct ElektrovoltWidgetView: View {
    let entry: ElektrovoltEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.dynamicTypeSize) private var typeSize
    private var paired: Bool { entry.module == .both }
    private var sideBySide: Bool { paired && family == .systemMedium }
    private var rowLimit: Int {
        if typeSize.isAccessibilitySize {
            return family == .systemLarge ? (paired ? 2 : 4) : (paired ? 1 : 2)
        }
        return family == .systemLarge ? (paired ? 3 : 7) : (paired ? 2 : 3)
    }
    var body: some View {
        Group {
            if sideBySide {
                HStack(alignment: .top, spacing: 12) {
                    taskSection(.home)
                    Divider()
                    taskSection(.work)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(entry.module.workspaces) { workspace in
                        taskSection(workspace)
                        if paired && workspace == .home { Divider() }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.locale, Locale(identifier: "pl_PL"))
        .font(BrandFont.body)
        .containerBackground(for: .widget) { Color(uiColor: .secondarySystemBackground) }
        .widgetURL(WidgetRoute.url(action: entry.snapshot == nil ? "widget-settings" : "open", workspace: entry.module == .home ? .home : .work))
    }
    private func taskSection(_ workspace: Workspace) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label { Text(workspace.rawValue) } icon: { Image("BrandLogo").resizable().scaledToFit().frame(width: 18, height: 18) }
                .font(BrandFont.caption.bold()).foregroundStyle(.white)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(workspace.color, in: Capsule())
            if let snapshot = entry.snapshot {
                let tasks = snapshot.items(in: workspace)
                if tasks.isEmpty {
                    Text("Brak zadań").font(BrandFont.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(tasks.prefix(family == .systemLarge && paired && !typeSize.isAccessibilitySize ? (workspace == .home ? 4 : 3) : rowLimit)) { item in
                        Link(destination: WidgetRoute.url(action: "record", workspace: workspace, recordID: item.id)) {
                            WidgetTaskRow(item: item, now: entry.date)
                        }
                    }
                    if tasks.count > (family == .systemLarge && paired ? (workspace == .home ? 4 : 3) : rowLimit) {
                        Link("Pokaż wszystkie (\(tasks.count))", destination: WidgetRoute.url(action: "open", workspace: workspace)).font(BrandFont.caption2).foregroundStyle(workspace.readableAccent)
                    }
                }
            } else {
                Text(entry.message ?? "Otwórz aplikację i połącz widżet w Ustawieniach.")
                    .font(BrandFont.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
struct WidgetTaskRow: View {
    let item: WidgetItem
    let now: Date
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: item.displayIcon).font(BrandFont.caption2)
                .foregroundStyle(item.workspace.readableAccent).padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text((item.number.map { "\($0). " } ?? "") + item.title).font(BrandFont.caption2).foregroundStyle(.primary).lineLimit(1)
                if let date = item.date {
                    Text(date, format: .dateTime.day().month())
                        .font(BrandFont.caption2)
                        .foregroundStyle(date < Calendar.current.startOfDay(for: now) ? Color.red : Color.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
struct ElektrovoltWidget: Widget {
    let kind = "ELEKTROVOLT.Today"
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: ModuleConfiguration.self, provider: ElektrovoltProvider()) { entry in
            ElektrovoltWidgetView(entry: entry)
        }
        .configurationDisplayName("EV app — Dom i Praca")
        .description("Lista niewykonanych zadań z podziałem na Dom i Pracę.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
