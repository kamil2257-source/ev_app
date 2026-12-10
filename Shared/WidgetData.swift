import Foundation

struct WidgetItem: Codable, Identifiable {
    var id: UUID
    var title: String
    var workspace: Workspace
    var date: Date?
    var kind: RecordKind
    var number: Int? = nil
    var iconSymbol: String? = nil
    var iconID: String? = nil
    var industry: String? = nil
    var displayIcon: String { iconSymbol ?? TaskIcons.symbol(id: iconID, workspace: workspace, kind: kind, industry: industry ?? "") }
}
struct WidgetSnapshot: Codable {
    var updated: Date
    var items: [WidgetItem]
    /// 3.0: wykonane dziś zadania z terminem na dziś (wg przestrzeni) — pierścień postępu widżetu „Dziś”. Brak w starszych kopiach.
    var doneToday: [String: Int]? = nil
    static func make(records: [Record], now: Date = Date()) -> WidgetSnapshot {
        let numbers = TaskOrder.numbers(records)
        let items = records.filter { $0.kind == .task && !$0.done }.map { entry in
            WidgetItem(id: entry.id, title: entry.title, workspace: entry.workspace,
                       date: entry.hasDate ? entry.date : entry.reminderEnabled ? entry.reminderDate : nil, kind: entry.kind, number: numbers[entry.id], iconSymbol: entry.displayIcon, iconID: entry.iconID, industry: entry.industry)
        }.sorted {
            if $0.date != $1.date { return ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        var done: [String: Int] = [:]
        for r in records where r.kind == .task && r.done && r.hasDate && Calendar.current.isDate(r.date, inSameDayAs: now) { done[r.workspace.rawValue, default: 0] += 1 }
        return WidgetSnapshot(updated: now, items: items, doneToday: done)
    }
    /// Postęp dnia: wykonane dziś / (wykonane dziś + otwarte na dziś + zaległe).
    func today(in modules: [Workspace], now: Date = Date()) -> (done: Int, open: Int, overdue: Int, progress: Double) {
        let start = Calendar.current.startOfDay(for: now), end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let open = modules.flatMap { items(in: $0) }.filter { ($0.date ?? .distantFuture) < end }
        let overdue = open.filter { ($0.date ?? .distantFuture) < start }.count
        let done = modules.reduce(0) { $0 + (doneToday?[$1.rawValue] ?? 0) }
        let total = done + open.count
        return (done, open.count - overdue, overdue, total == 0 ? 1 : Double(done) / Double(total))
    }
    // Also filter old snapshots, which could contain inspections and issues.
    func items(in module: Workspace) -> [WidgetItem] { items.filter { $0.workspace == module && $0.kind == .task } }
    func overdue(in module: Workspace, now: Date = Date()) -> Int {
        let start = Calendar.current.startOfDay(for: now)
        return items(in: module).filter { ($0.date ?? .distantFuture) < start }.count
    }
}
enum WidgetStorage {
    static var groupIDs: [String] {
        let configured = Bundle.main.object(forInfoDictionaryKey: "EVAppGroupID") as? String
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }
        return WidgetGroupResolver.identifiers(configured: configured, profile: profile)
    }
    static var snapshotURLs: [URL] {
        #if os(Linux)
        return []
        #else
        return groupIDs.compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)?.appendingPathComponent("elektrovolt-widget.json") }
        #endif
    }
    static func write(records: [Record]) throws -> Bool {
        let urls = snapshotURLs
        guard !urls.isEmpty else { return false }
        let data = try JSONEncoder().encode(WidgetSnapshot.make(records: records))
        var written = false
        var lastError: Error?
        for url in urls {
            do { try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]); written = true }
            catch { lastError = error }
        }
        if !written, let lastError { throw lastError }
        return written
    }
    static func read() -> WidgetSnapshot? {
        snapshotURLs.compactMap { url -> WidgetSnapshot? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
        }.max { $0.updated < $1.updated }
    }
}
struct WidgetRoute {
    let workspace: Workspace
    let action: String
    let recordID: UUID?
    init?(url: URL) {
        guard url.scheme == "elektrovolt", let action = url.host,
              ["open", "task", "folders", "record", "widget-settings"].contains(action),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let values = components.queryItems ?? []
        workspace = values.first(where: { $0.name == "module" })?.value == "home" ? .home : .work
        self.action = action
        recordID = values.first(where: { $0.name == "id" })?.value.flatMap(UUID.init(uuidString:))
    }
    static func url(action: String, workspace: Workspace, recordID: UUID? = nil) -> URL {
        var parts = URLComponents(); parts.scheme = "elektrovolt"; parts.host = action
        parts.queryItems = [URLQueryItem(name: "module", value: workspace == .home ? "home" : "work")]
        if let recordID { parts.queryItems?.append(URLQueryItem(name: "id", value: recordID.uuidString)) }
        return parts.url!
    }
}
