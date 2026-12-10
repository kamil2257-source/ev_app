import Foundation

struct EVAttachment: Identifiable, Equatable {
    var storageName: String
    var name: String
    var id: String { storageName }
    static func isSafe(_ name: String) -> Bool {
        name.range(of: "^[A-Fa-f0-9-]{36}\\.evfile$", options: .regularExpression) != nil && UUID(uuidString: String(name.dropLast(7))) != nil
    }
}
extension Record {
    var attachments: [EVAttachment] {
        get {
            guard case let .array(values)? = evFields["attachments"] else { return [] }
            return values.compactMap { value in
                guard case let .object(fields) = value,
                      let storageName = fields["file"]?.stringValue,
                      EVAttachment.isSafe(storageName),
                      let name = fields["name"]?.stringValue, !name.isEmpty else { return nil }
                return EVAttachment(storageName: storageName, name: name)
            }
        }
        set {
            var fields = evFields
            fields["attachments"] = .array(newValue.map { .object(["file": .string($0.storageName), "name": .string($0.name)]) })
            evFields = fields
        }
    }
    var managedFiles: [String] { photoIDs + attachments.map(\.storageName) }
}
