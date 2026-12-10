import Foundation
import CryptoKit
import Security

/// A local shortcut. The salt, pepper, key wrapper and attempt counter stay in this device's Keychain.
enum PasswordVaultDevicePin {
    private static let service = "pl.elektrovolt.serwis.vault-pin.v1"
    private static let mutex = NSLock()
    enum PinError: Error { case unavailable, incorrect(remaining: Int), disabled }
    /// After this many wrong PINs the shortcut is deleted and only the master password opens the vault.
    static let limit = 5

    struct Status {
        let legacy: Bool
        let remaining: Int
    }
    struct Item: Codable {
        let version: Int
        let binding: String
        let salt: String
        let pepper: String
        let wrapped: String
        var attempts: Int
        var lockedUntil: Date?
        // Wall time survives reboot. Uptime prevents advancing the system clock on the same boot.
        var lockUptime: TimeInterval?

        func cooldown(now: Date, uptime: TimeInterval) -> Date? {
            guard let until = lockedUntil else { return nil }
            var remaining = until.timeIntervalSince(now)
            if let start = lockUptime, uptime >= start {
                remaining = max(remaining, 3600 - (uptime - start))
            }
            return remaining > 0 ? now.addingTimeInterval(remaining) : nil
        }
        mutating func reserve() { attempts += 1; lockedUntil = nil; lockUptime = nil }
        mutating func succeed() { attempts = 0; lockedUntil = nil; lockUptime = nil }
    }
    private static func query(_ id: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: id.uuidString.lowercased()]
    }
    private static func binding(_ id: UUID, config: String) -> String {
        "\(id.uuidString.lowercased()):\(config)"
    }
    static func valid(_ pin: String) -> Bool {
        pin.utf8.count == 4 && pin.utf8.allSatisfy { (48...57).contains($0) }
    }
    static func prepare(pin: String, key: SymmetricKey, id: UUID, config: String) throws -> Item {
        guard valid(pin) else { throw PinError.incorrect(remaining: limit) }
        let salt = try PasswordVaultCrypto.random(16)
        let pepper = PasswordVaultCrypto.encode(try PasswordVaultCrypto.random(32))
        let wrapKey = try PasswordVaultCrypto.master("\(pin):\(pepper)", salt: salt)
        let bound = binding(id, config: config)
        let wrapped = try PasswordVaultCrypto.seal(key.withUnsafeBytes { Data($0) }, key: wrapKey, context: "EV-vault-device-pin-v1:\(bound)")
        return Item(version: 2, binding: bound, salt: PasswordVaultCrypto.encode(salt), pepper: pepper, wrapped: wrapped, attempts: 0)
    }
    private static func read(_ id: UUID) throws -> Item? {
        var q = query(id)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        return try JSONDecoder().decode(Item.self, from: data)
    }
    private static func write(_ item: Item, id: UUID) throws {
        let data = try JSONEncoder().encode(item), q = query(id)
        let update = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(update)) }
        var insert = q
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        insert[kSecValueData as String] = data
        let status = SecItemAdd(insert as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
    static func delete(_ id: UUID) { SecItemDelete(query(id) as CFDictionary) }
    static func remove(id: UUID) { mutex.lock(); defer { mutex.unlock() }; delete(id) }
    static func save(_ item: Item, id: UUID) throws {
        mutex.lock(); defer { mutex.unlock() }
        try write(item, id: id)
    }
    private static func boundItem(id: UUID, config: String) throws -> Item {
        guard var item = try read(id), (1...2).contains(item.version),
              item.binding == binding(id, config: config), item.attempts >= 0 else { throw PinError.unavailable }
        if item.attempts >= limit { delete(id); throw PinError.disabled }
        return item
    }
    static func status(id: UUID, config: String) -> Status? {
        mutex.lock(); defer { mutex.unlock() }
        guard let item = try? boundItem(id: id, config: config) else { return nil }
        return Status(legacy: item.version == 1, remaining: max(0, limit - item.attempts))
    }
    static func unlock(pin: String, id: UUID, config: String) throws -> SymmetricKey {
        mutex.lock(); defer { mutex.unlock() }
        var item = try boundItem(id: id, config: config)
        item.reserve()
        try write(item, id: id) // Reserve before deriving, including if the process terminates during this attempt.
        do {
            let validLength = item.version == 1 ? (6...10).contains(pin.utf8.count) : valid(pin)
            guard validLength, pin.utf8.allSatisfy({ (48...57).contains($0) }) else { throw PinError.incorrect(remaining: 0) }
            let wrapKey = try PasswordVaultCrypto.master("\(pin):\(item.pepper)", salt: PasswordVaultCrypto.decode(item.salt))
            let raw = try PasswordVaultCrypto.open(item.wrapped, key: wrapKey, context: "EV-vault-device-pin-v1:\(item.binding)")
            guard raw.count == 32 else { throw PinError.incorrect(remaining: 0) }
            item.succeed()
            try write(item, id: id)
            return SymmetricKey(data: raw)
        } catch {
            if item.attempts >= limit { delete(id); throw PinError.disabled }
            throw PinError.incorrect(remaining: limit - item.attempts)
        }
    }
}
