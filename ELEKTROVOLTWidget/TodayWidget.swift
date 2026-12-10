import WidgetKit
import SwiftUI

/// Widżet „Dziś” (3.0): pierścień postępu dnia, zaległe i najbliższe zadania — szklany styl w oryginalnych kolorach.
struct TodayWidgetView: View {
    let entry: ElektrovoltEntry
    @Environment(\.widgetFamily) private var family
    private var modules: [Workspace] { entry.module.workspaces }
    private var accent: Color { entry.module == .home ? Workspace.home.color : Workspace.work.color }
    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                let t = snapshot.today(in: modules, now: entry.date)
                let upcoming = modules.flatMap { snapshot.items(in: $0) }.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
                if family == .systemSmall {
                    VStack(spacing: 8) {
                        ring(t.progress, done: t.done, total: t.done + t.open + t.overdue).frame(width: 86, height: 86)
                        counters(t.open, t.overdue)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 14) {
                            ring(t.progress, done: t.done, total: t.done + t.open + t.overdue).frame(width: 78, height: 78)
                            VStack(alignment: .leading, spacing: 4) {
                                header
                                Text(entry.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(BrandFont.caption).foregroundStyle(.white.opacity(0.7))
                                counters(t.open, t.overdue)
                            }
                            Spacer(minLength: 0)
                        }
                        if !upcoming.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(upcoming.prefix(family == .systemLarge ? 7 : 2)) { item in
                                    Link(destination: WidgetRoute.url(action: "record", workspace: item.workspace, recordID: item.id)) { row(item) }
                                }
                            }
                        } else {
                            Text("Wszystko zrobione. Dobra robota!").font(BrandFont.caption).foregroundStyle(.white.opacity(0.75))
                        }
                        Spacer(minLength: 0)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    header
                    Text(entry.message ?? "Otwórz aplikację i połącz widżet w Ustawieniach.").font(BrandFont.caption).foregroundStyle(.white.opacity(0.75))
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .environment(\.locale, Locale(identifier: "pl_PL"))
        .containerBackground(for: .widget) {
            ZStack {
                LinearGradient(colors: [Color(red: 0.03, green: 0.06, blue: 0.12), Color(red: 0.07, green: 0.14, blue: 0.22)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(accent.opacity(0.35)).blur(radius: 40).offset(x: -70, y: -60)
                Circle().fill((entry.module == .both ? Workspace.home.color : accent).opacity(0.22)).blur(radius: 46).offset(x: 90, y: 70)
            }
        }
        .widgetURL(WidgetRoute.url(action: entry.snapshot == nil ? "widget-settings" : "open", workspace: entry.module == .home ? .home : .work))
    }
    private var header: some View {
        HStack(spacing: 5) {
            Image("BrandLogo").resizable().scaledToFit().frame(width: 16, height: 16)
            Text(entry.module == .both ? "Dziś · Dom i Praca" : "Dziś · " + (entry.module == .home ? "Dom" : "Praca")).font(BrandFont.caption.bold()).foregroundStyle(.white)
        }
    }
    private func ring(_ progress: Double, done: Int, total: Int) -> some View {
        ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 9)
            Circle().trim(from: 0, to: max(0.001, progress))
                .stroke(AngularGradient(colors: entry.module == .both ? [Workspace.home.color, Workspace.work.color, Workspace.home.color] : [accent.opacity(0.7), accent], center: .center), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(Int((progress * 100).rounded()))%").font(BrandFont.number(19, .bold)).foregroundStyle(.white).monospacedDigit()
                Text("\(done)/\(total)").font(BrandFont.caption2).foregroundStyle(.white.opacity(0.65))
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel("Postęp dnia \(Int((progress * 100).rounded())) procent, wykonano \(done) z \(total)")
    }
    private func counters(_ open: Int, _ overdue: Int) -> some View {
        HStack(spacing: 6) {
            pill("\(open) na dziś", .white.opacity(0.14), .white)
            if overdue > 0 { pill("\(overdue) zaległe", Color.red.opacity(0.85), .white) }
        }
    }
    private func pill(_ text: String, _ fill: Color, _ fg: Color) -> some View {
        Text(text).font(BrandFont.caption2.bold()).foregroundStyle(fg).padding(.horizontal, 8).padding(.vertical, 3).background(fill, in: Capsule())
    }
    private func row(_ item: WidgetItem) -> some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 2).fill(item.workspace.color).frame(width: 3, height: 16)
            Text((item.number.map { "\($0). " } ?? "") + item.title).font(BrandFont.caption).foregroundStyle(.white).lineLimit(1)
            Spacer(minLength: 4)
            if let date = item.date {
                Text(date, format: .dateTime.day().month(.abbreviated)).font(BrandFont.caption2)
                    .foregroundStyle(date < Calendar.current.startOfDay(for: entry.date) ? Color(red: 1, green: 0.55, blue: 0.55) : .white.opacity(0.6))
            }
        }
    }
}

struct TodayWidget: Widget {
    let kind = "ELEKTROVOLT.Day"
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: ModuleConfiguration.self, provider: ElektrovoltProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("EV app — Dziś")
        .description("Postęp dnia z pierścieniem, zaległe i najbliższe zadania.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct EVWidgets: WidgetBundle {
    var body: some Widget {
        ElektrovoltWidget()
        TodayWidget()
    }
}
