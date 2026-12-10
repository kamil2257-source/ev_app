import Foundation
import CryptoKit
import LocalAuthentication
import Security

enum PasswordVaultBiometrics {
    private static let service = "pl.elektrovolt.serwis.password-vault"
    static var available: Bool {
        let context = LAContext(); var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) && context.biometryType == .faceID
    }
    static func enrolled(vaultID: UUID) -> Bool {
        let context = LAContext()
        context.interactionNotAllowed = true
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: vaultID.uuidString.lowercased(),
            kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationContext as String: context]
        var metadata: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &metadata)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }
    static func save(_ key: SymmetricKey, vaultID: UUID) throws {
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .biometryCurrentSet, &error) else {
            if let error { throw error.takeRetainedValue() as Error }
            throw PasswordVaultCrypto.VaultError.invalid
        }
        let account = vaultID.uuidString.lowercased()
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        if enrolled(vaultID: vaultID) {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        }
        var insert = query
        insert[kSecAttrAccessControl as String] = access
        insert[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        let status = SecItemAdd(insert as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
    static func load(vaultID: UUID, context: LAContext) throws -> SymmetricKey {
        context.localizedReason = "Odblokuj sejf EV app za pomocą Face ID"
        context.localizedFallbackTitle = ""
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: vaultID.uuidString.lowercased(), kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne, kSecUseAuthenticationContext as String: context]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, data.count == 32 else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return SymmetricKey(data: data)
    }
    static func remove(vaultID: UUID) throws {
        let status = SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: vaultID.uuidString.lowercased()] as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}
