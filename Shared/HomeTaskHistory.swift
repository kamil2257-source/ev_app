import Foundation

enum HomeTaskHistory {
    static func records(_ records: [Record]) -> [Record] {
        let dates = Dictionary(records.filter { $0.workspace == .home && $0.kind == .work && $0.hasDate }.map { ($0.id, $0.date) }, uniquingKeysWith: { first, _ in first })
        return records.filter { $0.isHomeTask && $0.done }.sorted { a, b in
            let da = a.historyID.flatMap { dates[$0] } ?? a.created
            let db = b.historyID.flatMap { dates[$0] } ?? b.created
            return da > db
        }
    }
}
