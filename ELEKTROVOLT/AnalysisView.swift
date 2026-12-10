import SwiftUI
import Charts

struct AnalysisView: View {
    @EnvironmentObject private var store: Store
    let workspace: Workspace
    private var tasks: [Record] { store.list(workspace).filter { $0.isAction } }
    private var counts: [(String, Int)] {
        [("Do zrobienia", tasks.filter { !$0.done && $0.taskStatus == "open" }.count),
         ("W toku", tasks.filter { !$0.done && $0.taskStatus == "progress" }.count),
         ("Zablokowane", tasks.filter { !$0.done && $0.taskStatus == "blocked" }.count),
         ("Wykonane", tasks.filter { $0.done }.count)]
    }
    var body: some View {
        List {
            Section("Realizacja zadań") {
                let done = tasks.filter { $0.done }.count
                Text("\(tasks.isEmpty ? 0 : Int(Double(done) / Double(tasks.count) * 100))%")
                    .font(BrandFont.largeTitle.bold()).foregroundStyle(workspace.readableAccent)
                Text("\(done) z \(tasks.count) wykonanych")
                if !tasks.isEmpty {
                    Chart(Array(counts.enumerated()), id: \.offset) { _, item in
                        BarMark(x: .value("Liczba", item.1), y: .value("Status", item.0))
                            .foregroundStyle(workspace.readableAccent)
                    }.frame(height: 200)
                }
                ForEach(Array(counts.enumerated()), id: \.offset) { _, item in
                    LabeledContent(item.0, value: "\(item.1)")
                }
            }
            Section("Terminy") {
                LabeledContent("Po terminie", value: "\(tasks.filter { !$0.done && $0.hasDate && $0.date < Calendar.current.startOfDay(for: Date()) }.count)")
                LabeledContent("Na dziś", value: "\(tasks.filter { !$0.done && $0.hasDate && Calendar.current.isDateInToday($0.date) }.count)")
            }
            Section(workspace == .home ? "Wykonane zadania w miesiącach" : "Wykonane prace w miesiącach") {
                Chart(monthly(done: true), id: \.0) { item in
                    BarMark(x: .value("Miesiąc", item.0), y: .value("Liczba", item.1)).foregroundStyle(workspace.readableAccent)
                        .annotation(position: .top) { Text("\(Int(item.1))").font(BrandFont.caption2) }
                }.frame(height: 180)
                Text("Ostatnie 6 miesięcy według daty wykonania.").font(BrandFont.caption).foregroundStyle(.secondary)
            }
            if workspace == .work {
                Section("Czas pracy w miesiącach") {
                    Chart(monthly(done: false), id: \.0) { item in
                        BarMark(x: .value("Miesiąc", item.0), y: .value("Godziny", item.1)).foregroundStyle(workspace.readableAccent)
                            .annotation(position: .top) { Text(item.1.formatted(.number.precision(.fractionLength(0...1))) + " h").font(BrandFont.caption2) }
                    }.frame(height: 180)
                    Text("Suma godzin z modułu Godziny pracy (bez urlopów i dni wolnych).").font(BrandFont.caption).foregroundStyle(.secondary)
                }
            }
            Section { Text("Wszystkie wpisy modułu \(workspace.rawValue). Statystyki obliczane z zapisanych danych.").foregroundStyle(.secondary) }
        }.navigationTitle("Analiza i statystyki")
    }
    /// Ostatnie 6 miesięcy: liczba wykonanych (done == true) albo godziny pracy (done == false).
    private func monthly(done: Bool) -> [(String, Double)] {
        let calendar = Calendar.current, now = Date()
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "pl_PL"); formatter.dateFormat = "LLL"
        return (0..<6).reversed().compactMap { back -> (String, Double)? in
            guard let month = calendar.date(byAdding: .month, value: -back, to: now) else { return nil }
            let c = calendar.dateComponents([.year, .month], from: month)
            let key = String(format: "%04d-%02d-", c.year ?? 0, c.month ?? 0)
            if done {
                let source = workspace == .home ? HomeTaskHistory.records(store.records) : store.list(.work, .work)
                return (formatter.string(from: month), Double(source.filter { calendar.isDate($0.date, equalTo: month, toGranularity: .month) }.count))
            }
            let minutes = store.records.compactMap(\.workHours).filter { $0.kind == "work" && $0.day.hasPrefix(key) }.reduce(0) { $0 + $1.minutes }
            return (formatter.string(from: month), Double(minutes) / 60)
        }
    }
}

extension Record {
    var taskStatus: String {
        get { done ? "done" : (["progress", "blocked"].contains(evFields["taskStatus"]?.stringValue ?? "") ? evFields["taskStatus"]!.stringValue! : "open") }
        // Wybór „Do zrobienia”, „W toku” lub „Zablokowane” przy wykonanym wpisie otwiera go ponownie.
        set { if newValue != "done" { done = false }; evFields["taskStatus"] = .string(newValue) }
    }
    var statusColor: Color {
        switch taskStatus {
        case "done": return Color(red: 0.22, green: 0.65, blue: 0.45)
        case "progress": return .orange
        case "blocked": return .red
        default: return workspace.readableAccent
        }
    }
}

struct NotificationsView: View {
    @EnvironmentObject private var store: Store
    let workspace: Workspace
    var body: some View {
        List {
            let entries = store.list(workspace).filter { !$0.done && ($0.hasDate || $0.reminderEnabled) }.sorted { ($0.reminderEnabled ? $0.reminderDate : $0.date) < ($1.reminderEnabled ? $1.reminderDate : $1.date) }
            if entries.isEmpty { Text("Brak nadchodzących przypomnień").foregroundStyle(.secondary) }
            ForEach(entries) { entry in RecordLink(entry: entry) }
        }.navigationTitle("Powiadomienia")
    }
}
