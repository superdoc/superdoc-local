import CryptoKit
import Foundation
import Security

@main
struct RecoveryProof {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let service = "dev.superdoc.local.test." + UUID().uuidString
        defer {
            try? FileManager.default.removeItem(at: root)
            SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service] as CFDictionary)
        }
        let store = try RecoveryStore(directory: root, keyService: service)
        let id = UUID()
        let content = Data("Private synthetic comment and document content".utf8)
        let original = RecoveryDocument(id: id, name: "Private filename.docx", bytes: content,
            revision: "one", date: Date())
        try store.save(original)
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        precondition(files.count == 1 && files[0].lastPathComponent == id.uuidString + ".recovery")
        let cipher = try Data(contentsOf: files[0])
        precondition(cipher.range(of: content) == nil)
        precondition(cipher.range(of: Data(original.name.utf8)) == nil)
        let reopened = try RecoveryStore(directory: root, keyService: service).documents()
        precondition(reopened.count == 1 && reopened[0].bytes == content)
        try store.save(RecoveryDocument(id: id, name: original.name, bytes: Data("Updated".utf8),
            revision: "two", date: Date()))
        let updated = try store.documents()
        precondition(updated.count == 1 && updated[0].revision == "two")
        var damaged = try Data(contentsOf: files[0])
        damaged[damaged.count - 1] ^= 1
        try damaged.write(to: files[0], options: .atomic)
        do { _ = try store.documents(); fatalError("Tampered checkpoint accepted") } catch {}
        // A missing key cannot replace the key for existing recovery data.
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service] as CFDictionary)
        do { _ = try store.documents(); fatalError("Missing key accepted") } catch {}
        try store.removeAll()
        let empty = try store.documents()
        precondition(empty.isEmpty)
        print("PASS: encrypted recovery, restart, atomic replacement, tamper rejection, missing key, deletion")
    }
}
