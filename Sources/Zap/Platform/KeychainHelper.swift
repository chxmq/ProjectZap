import Foundation
import Security

enum KeychainHelper {
#if DEBUG
    // shortcut: debug builds keep keys UNENCRYPTED in a private file, because a self-signed build re-prompts for
    // Keychain after every rebuild. Remove this branch once builds are signed with an Apple Development certificate.
    static let storeName = "a private file on this Mac (not encrypted)"

    static var file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ZapDevKeys", isDirectory: true).appendingPathComponent("keys.json")

    static func set(_ value: String, for account: String) throws {
        var keys = try load()
        keys[account] = value
        try save(keys)
    }

    static func get(_ account: String) -> String? {
        (try? load())?[account]
    }

    static func delete(_ account: String) throws {
        var keys = try load()
        keys[account] = nil
        try save(keys)
    }

    /// Throws on an unreadable file, so a save cannot silently erase the other keys.
    private static func load() throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
    }

    private static func save(_ keys: [String: String]) throws {
        let folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try JSONEncoder().encode(keys).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
#else
    static let storeName = "your Keychain"

    private static let service = "com.zap.app.apikeys"

    /// Store or update a value. Strategy:
    ///   1. Try `SecItemUpdate` first to preserve the existing ACL — this stops
    ///      macOS from re-prompting the user on every rebuild.
    ///   2. If the item doesn't exist yet, `SecItemAdd`.
    ///   3. If the update or add fails because of a stale ACL or duplicate
    ///      conflict (common when the signing identity changed earlier in
    ///      this project's life), wipe the entry and add a fresh one.
    static func set(_ value: String, for account: String) throws {
        guard let data = value.data(using: .utf8) else { return }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        let updateAttributes: [String: Any] = [kSecValueData as String: data]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, updateAttributes as CFDictionary)
        if updateStatus == errSecSuccess { return }

        // If user denied the auth prompt, surface that directly — don't loop.
        if updateStatus == errSecAuthFailed {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecAuthFailed))
        }

        // Attempt 2: add fresh.
        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus == errSecSuccess { return }
            // Fall through to delete-then-add fallback.
        }

        // Attempt 3: stale ACL or duplicate — wipe and re-add.
        SecItemDelete(baseQuery as CFDictionary)
        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let finalStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard finalStatus == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(finalStatus))
        }
    }

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
#endif
}
