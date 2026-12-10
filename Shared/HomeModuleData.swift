import Foundation
indirect enum EVJSONValue: Codable, Equatable {
    case null, bool(Bool), integer(Int64), number(Double), string(String)
    case array([EVJSONValue]), object([String: EVJSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Int64.self) { self = .integer(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([EVJSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: EVJSONValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}
extension EVJSONValue {
    var objectValue: [String: EVJSONValue]? { if case .object(let value) = self { return value }; return nil }
    var stringValue: String? { if case .string(let value) = self { return value }; return nil }
    var integerValue: Int64? { if case .integer(let value) = self { return value }; return nil }
}
extension Record {
    // An offline conflict can create two rows from one authenticated vault
    // payload. Preserve the original AAD on the copy, including repeat conflicts.
    var vaultItemDataID: String? {
        if let origin = evFields["vaultOriginID"] {
            guard let text = origin.stringValue, let uuid = UUID(uuidString: text) else { return nil }
            return uuid.uuidString.lowercased()
        }
        return id.uuidString.lowercased()
    }
    func conflictCopy() -> Record {
        var copy = self
        if evFields["entity"]?.stringValue == "passwordVaultItem" {
            if copy.evFields["vaultOriginID"] == nil { copy.evFields["vaultOriginID"] = .string(id.uuidString.lowercased()) }
        } else { copy.title += " (kopia zmiany)" }
        copy.id = UUID(); copy.historyID = nil; copy.nextID = nil
        return copy
    }
    var evFields: [String: EVJSONValue] {
        get { ev?.objectValue ?? [:] }
        set { ev = .object(newValue) }
    }
}

extension Record {
    var isVaultRecord: Bool { (evFields["entity"]?.stringValue ?? "").hasPrefix("passwordVault") }
    var isHomeModuleRecord: Bool { isVaultRecord || ["homeFinance", "homeMealPlan", "homeShopping", "homeBudget", "homePayment", "workMonthNote", "workManual"].contains(evFields["entity"]?.stringValue ?? "") }
}
