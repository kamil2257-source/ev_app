import Foundation

// Ordinal positions are derived from the same data on both platforms.
// Filtering, completion and deadline changes never alter the ordering.
enum TaskOrder {
    static func numbers(_ records: [Record]) -> [UUID: Int] {
        var result: [UUID: Int] = [:]
        for workspace in Workspace.allCases {
            let tasks = records.filter { $0.kind == .task && $0.workspace == workspace }.sorted {
                if $0.created != $1.created { return $0.created < $1.created }
                return $0.id.uuidString.uppercased() < $1.id.uuidString.uppercased()
            }
            for (index, task) in tasks.enumerated() { result[task.id] = index + 1 }
        }
        return result
    }
}
