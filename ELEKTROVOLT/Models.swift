import Foundation

enum Workspace: String, Codable, CaseIterable, Identifiable {
    case home = "Dom", work = "Praca"
    var id: String { rawValue }
}
enum RecordKind: String, Codable, CaseIterable, Identifiable {
    case task = "Zadanie", site = "Obiekt", device = "Urządzenie"
    case inspection = "Przegląd", issue = "Usterka", work = "Wykonana praca"
    case note = "Notatka", estimate = "Kosztorys", folder = "Folder robót"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .task: return "checklist"
        case .site: return "building.2"
        case .device: return "cpu"
        case .inspection: return "list.bullet.clipboard"
        case .issue: return "exclamationmark.triangle"
        case .work: return "checkmark.seal"
        case .note: return "note.text"
        case .estimate: return "plus.forwardslash.minus"
        case .folder: return "folder"
        }
    }
}
struct Checkpoint: Identifiable, Codable {
    var id = UUID()
    var title = ""
    var done = false
    var service = false
}
struct CostLine: Identifiable, Codable {
    var id = UUID()
    var title = ""
    var quantity: Double = 1
    var unit = "szt."
    var price: Double = 0
    var labor = false
    var total: Double { quantity * price }
}
struct Record: Identifiable, Codable {
    var id = UUID()
    var workspace: Workspace = .work
    var kind: RecordKind = .task
    var title = ""
    var notes = ""
    var important = ""
    var deviceID: UUID?
    var siteID: UUID?
    var folderID: UUID?
    var address = ""
    var model = ""
    var serial = ""
    var industry = "Teletechnika"
    var service = false
    var urgency = "Normalna"
    var done = false
    var hasDate = false
    var date = Date()
    var reminderEnabled = false
    var reminderDate = Date().addingTimeInterval(3600)
    var repeatMonths = 0
    var checkpoints: [Checkpoint] = []
    var photoIDs: [String] = []
    var costs: [CostLine] = []
    var vat: Double = 23
    var created = Date()
    var historyID: UUID?
    var nextID: UUID?
    var iconID: String? = nil
    var ev: EVJSONValue?
    var workHours: WorkHours?
    var displayIcon: String { TaskIcons.symbol(id: iconID, workspace: workspace, kind: kind, industry: industry) }
    var isCompleted: Bool { done || kind == .work }
    var net: Double { costs.reduce(0) { $0 + $1.total } }
    var gross: Double { net * (1 + vat / 100) }
    var isHomeTask: Bool { workspace == .home && kind == .task }
    var isAction: Bool { [.task, .inspection, .issue].contains(kind) }
    var alarmDate: Date? { reminderEnabled && !done ? reminderDate : nil }
}
struct PhotoBlob: Codable {
    let name: String
    let data: Data
}
struct Backup: Codable {
    var version = 1
    var records: [Record]
    var photos: [PhotoBlob]
}
let industries = ["Elektryka", "Teletechnika", "Informatyka", "RTV / SAT", "Automatyka", "SSWiN", "CCTV", "Kontrola dostępu", "Ochrona ppoż.", "HVAC", "IT / LAN", "Inne"]
func industrySymbol(_ industry: String) -> String {
    switch industry {
    case "Elektryka": return "bolt.fill"
    case "Teletechnika": return "antenna.radiowaves.left.and.right"
    case "Informatyka": return "desktopcomputer"
    case "RTV / SAT": return "tv"
    case "Automatyka": return "gearshape.2.fill"
    case "SSWiN": return "shield.fill"
    case "CCTV": return "video.fill"
    case "Kontrola dostępu": return "key.fill"
    case "Ochrona ppoż.": return "flame.fill"
    case "HVAC": return "fanblades.fill"
    case "IT / LAN": return "network"
    default: return "wrench.and.screwdriver.fill"
    }
}
func currency(_ value: Double) -> String {
    value.formatted(.currency(code: "PLN").locale(Locale(identifier: "pl_PL")))
}

extension Record {
    /// Powtórzony tytuł dostaje numer: „Elektrozaczep Zambrów” → „Elektrozaczep Zambrów#2”, „#3”… (jak w Windows).
    /// Zadania, usterki i przeglądy to jedna lista; inne rodzaje i moduły liczą się osobno.
    static func uniqueTitle(_ entry: Record, among records: [Record]) -> String {
        let numbered: [RecordKind] = [.task, .inspection, .issue, .site, .device, .note, .estimate, .folder]
        let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, numbered.contains(entry.kind), entry.ev == nil || entry.evFields["entity"] == nil, entry.workHours == nil else { return entry.title }
        func key(_ t: String) -> String { t.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: Locale(identifier: "pl_PL")) }
        let taken = Set(records.filter { other in
            other.id != entry.id && other.workspace == entry.workspace && other.evFields["entity"] == nil && other.workHours == nil &&
                (entry.isAction ? other.isAction : other.kind == entry.kind)
        }.map { key($0.title) })
        guard taken.contains(key(title)) else { return title }
        let base = title.replacingOccurrences(of: #"\s*#\d+$"#, with: "", options: .regularExpression)
        var n = 2
        while taken.contains(key(base + "#\(n)")) { n += 1 }
        return base + "#\(n)"
    }
}
