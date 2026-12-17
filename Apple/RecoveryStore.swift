import CryptoKit
import Foundation
import Security

struct RecoveryDocument: Codable, Sendable {
    let id: UUID
    let name: String
    let bytes: Data
    let revision: String
    let date: Date
}

struct RecoveryStore: Sendable {
    let directory: URL
    let keyService: String

    init(directory suppliedDirectory: URL? = nil, keyService: String = "dev.superdoc.local.recovery") throws {
        self.keyService = keyService
        directory = try suppliedDirectory ?? FileManager.default.url(for: .applicationSupportDirectory,
            in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("SuperDoc Local/Recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        var protected = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try protected.setResourceValues(values)
    }

    func loadKey() throws -> SymmetricKey {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keyService,
            kSecAttrAccount as String: "document-key",
            // This store uses the legacy login Keychain. Its ACL checks need
            // the legacy fail-only UI policy, even on current macOS releases.
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne]) { _, new in new } as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }
        guard status == errSecItemNotFound else { throw RecoveryError.keychain(status) }
        // Missing keys must never silently replace the key for retained checkpoints.
        guard try files().isEmpty else { throw RecoveryError.missingKey }
        let created = SymmetricKey(size: .bits256)
        let data = created.withUnsafeBytes { Data($0) }
        let added = SecItemAdd(query.merging([kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { _, new in new } as CFDictionary, nil)
        if added == errSecDuplicateItem { return try loadKey() }
        guard added == errSecSuccess else { throw RecoveryError.keychain(added) }
        return created
    }

    private func files() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: nil).filter { $0.pathExtension == "recovery" }
    }

    func save(_ document: RecoveryDocument, using suppliedKey: SymmetricKey? = nil) throws {
        let encoded = try PropertyListEncoder().encode(document)
        let encryptionKey = try suppliedKey ?? loadKey()
        guard let encrypted = try AES.GCM.seal(encoded, using: encryptionKey).combined else {
            throw RecoveryError.unavailable
        }
        let url = directory.appendingPathComponent(document.id.uuidString + ".recovery")
        try encrypted.write(to: url, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        guard try Data(contentsOf: url) == encrypted else { throw RecoveryError.unavailable }
    }

    func documents() throws -> [RecoveryDocument] {
        let urls = try files()
        guard !urls.isEmpty else { return [] }
        let encryptionKey = try loadKey()
        return try urls.map { url in
            let sealed = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
            return try PropertyListDecoder().decode(RecoveryDocument.self,
                from: AES.GCM.open(sealed, using: encryptionKey))
        }.sorted { $0.date > $1.date }
    }

    func remove(_ id: UUID) throws {
        let url = directory.appendingPathComponent(id.uuidString + ".recovery")
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    func removeAll() throws {
        for url in try files() { try FileManager.default.removeItem(at: url) }
    }
}

enum RecoveryError: LocalizedError {
    case unavailable
    case missingKey
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .missingKey:
            "Recovery key is missing. Save your edits to a Word file. Existing recovery copies have been kept."
        case .keychain:
            "Recovery cannot access your login Keychain. Save your edits to a Word file."
        case .unavailable:
            "Recovery is unavailable. Save your edits to a Word file."
        }
    }
}
