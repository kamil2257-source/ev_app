import Foundation
import CryptoKit
import CommonCrypto
import Security

enum PasswordVaultCrypto {
    static let rounds: UInt32 = 600_000
    static func random(_ count: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = bytes.withUnsafeMutableBytes { buffer in SecRandomCopyBytes(kSecRandomDefault, count, buffer.baseAddress!) }
        guard status == errSecSuccess else { throw VaultError.invalid }
        return Data(bytes)
    }
    static func encode(_ data: Data) -> String { data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
    static func decode(_ value: String) throws -> Data {
        var input = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        input += String(repeating: "=", count: (4 - input.count % 4) % 4)
        guard let data = Data(base64Encoded: input) else { throw VaultError.invalid }; return data
    }
    static func master(_ password: String, salt: Data) throws -> SymmetricKey {
        let passwordBytes = Array(password.utf8); var result = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { saltBytes in
            passwordBytes.withUnsafeBytes { passBytes in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), passBytes.baseAddress?.assumingMemoryBound(to: Int8.self), passwordBytes.count, saltBytes.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &result, result.count)
            }
        }
        guard status == kCCSuccess else { throw VaultError.invalid }
        return SymmetricKey(data: result)
    }
    static func seal(_ data: Data, key: SymmetricKey, context: String) throws -> String {
        let box = try AES.GCM.seal(data, using: key, authenticating: Data(context.utf8))
        guard let combined = box.combined else { throw VaultError.invalid }; return encode(combined)
    }
    static func open(_ value: String, key: SymmetricKey, context: String) throws -> Data {
        try AES.GCM.open(AES.GCM.SealedBox(combined: decode(value)), using: key, authenticating: Data(context.utf8))
    }
    struct Envelope: Codable { let version: Int; var salt: String; let iterations: Int; var masterWrap: String; let recoveryWrap: String; let keyCheck: String }
    static func validate(_ e: Envelope) throws {
        guard e.version == 1, e.iterations == Int(rounds), try decode(e.salt).count == 16 else { throw VaultError.invalid }
    }
    static func create(_ password: String) throws -> (Envelope, SymmetricKey, String) {
        guard password.count >= 12 else { throw VaultError.short }
        let raw = try random(32), salt = try random(16), recovery = try random(32)
        let e = try Envelope(version: 1, salt: encode(salt), iterations: Int(rounds), masterWrap: seal(raw, key: master(password, salt: salt), context: "EV-vault-master-v1"), recoveryWrap: seal(raw, key: SymmetricKey(data: recovery), context: "EV-vault-recovery-v1"), keyCheck: seal(Data("EV-vault-valid".utf8), key: SymmetricKey(data: raw), context: "EV-vault-check-v1"))
        return (e, SymmetricKey(data: raw), encode(recovery))
    }
    static func verify(_ e: Envelope, key: SymmetricKey) throws {
        try validate(e)
        guard try open(e.keyCheck, key: key, context: "EV-vault-check-v1") == Data("EV-vault-valid".utf8) else { throw VaultError.invalid }
    }
    static func unlock(_ e: Envelope, password: String) throws -> SymmetricKey {
        try validate(e)
        let key = try SymmetricKey(data: open(e.masterWrap, key: master(password, salt: decode(e.salt)), context: "EV-vault-master-v1"))
        try verify(e, key: key)
        return key
    }
    static func recover(_ e: Envelope, code: String) throws -> SymmetricKey {
        try validate(e); let recovery = try decode(code.trimmingCharacters(in: .whitespacesAndNewlines))
        guard recovery.count == 32 else { throw VaultError.invalid }
        let key = try SymmetricKey(data: open(e.recoveryWrap, key: SymmetricKey(data: recovery), context: "EV-vault-recovery-v1"))
        try verify(e, key: key)
        return key
    }
    static func changePassword(_ e: Envelope, key: SymmetricKey, password: String) throws -> Envelope {
        guard password.count >= 12 else { throw VaultError.short }; try validate(e); try verify(e, key: key)
        let salt = try random(16); var updated = e
        updated.salt = encode(salt)
        updated.masterWrap = try seal(key.withUnsafeBytes { Data($0) }, key: master(password, salt: salt), context: "EV-vault-master-v1")
        return updated
    }
    static func encryptEntry<T: Encodable>(_ item: T, key: SymmetricKey) throws -> String {
        try seal(JSONEncoder().encode(item), key: key, context: "EV-vault-entry-v1")
    }
    static func decryptEntry<T: Decodable>(_ type: T.Type, value: String, key: SymmetricKey) throws -> T {
        try JSONDecoder().decode(type, from: open(value, key: key, context: "EV-vault-entry-v1"))
    }
    static func generate(length: Int = 20) throws -> String {
        guard (12...128).contains(length) else { throw VaultError.invalid }
        let groups = [Array("ABCDEFGHJKLMNPQRSTUVWXYZ"), Array("abcdefghijkmnopqrstuvwxyz"), Array("23456789"), Array("!@#%+-_=")]
        func choice(_ options: [Character]) throws -> Character {
            let maxValue = 256 - 256 % options.count
            while true { let byte = Int(try random(1).first!); if byte < maxValue { return options[byte % options.count] } }
        }
        var result = try groups.map(choice)
        let all = groups.flatMap { $0 }
        while result.count < length { result.append(try choice(all)) }
        // Fisher–Yates with rejection sampling; no predictable PRNG.
        for i in stride(from: result.count - 1, through: 1, by: -1) {
            let bound = i + 1, maxValue = 256 - 256 % bound
            var byte: Int
            repeat { byte = Int(try random(1).first!) } while byte >= maxValue
            result.swapAt(i, byte % bound)
        }
        return String(result)
    }
    enum VaultError: LocalizedError {
        case invalid, short
        var errorDescription: String? { self == .short ? "Hasło główne musi mieć co najmniej 12 znaków." : "Nieprawidłowy lub uszkodzony sejf." }
    }
}
