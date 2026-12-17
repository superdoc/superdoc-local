import Foundation
import FileProvider

@main
struct FileTests {
    static func main() throws {
        let unavailable = NSError(domain: NSFileProviderErrorDomain,
                                  code: NSFileProviderError.serverUnreachable.rawValue)
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError,
                              userInfo: [NSUnderlyingErrorKey: unavailable])
        let guidance = FileStore.openFailureDescription(wrapped)
        precondition(guidance.contains("download the file in Finder"))
        precondition(!guidance.contains("NSFileProviderErrorDomain"))
        let unauthenticated = NSError(domain: NSFileProviderErrorDomain,
                                      code: NSFileProviderError.notAuthenticated.rawValue)
        precondition(FileStore.openFailureDescription(unauthenticated).contains("Sign in"))
        precondition(FileStore.openFailureDescription(DocumentFileError.invalid) == DocumentFileError.invalid.localizedDescription)
        let source = URL(fileURLWithPath: "fixtures/Review example.docx")
        let fixture = try FileStore.read(source)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = dir.appendingPathComponent("test.docx")
        let copy = dir.appendingPathComponent("copy.docx")
        var changed = fixture.data
        changed.append(0)
        let first = try FileStore.write(fixture.data, to: target, baseline: nil)
        precondition(first == fixture.digest)
        let next = try FileStore.write(changed, to: target, baseline: first)
        precondition(next == FileStore.digest(changed))
        do {
            _ = try FileStore.write(fixture.data, to: target, baseline: first)
            preconditionFailure("External change was overwritten")
        } catch DocumentFileError.changed {}
        let afterConflict = try FileStore.read(target)
        precondition(afterConflict.data == changed)
        let confirmed = try FileStore.write(changed, to: target, baseline: first, previousWrite: next)
        precondition(confirmed == next)
        do {
            _ = try FileStore.write(changed, to: target, baseline: next, excluding: target)
            preconditionFailure("A copy cannot replace the original")
        } catch DocumentFileError.sameFile {}
        _ = try FileStore.write(changed, to: copy, baseline: nil, excluding: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: target.path)
        do {
            _ = try FileStore.write(fixture.data, to: target, baseline: next)
            preconditionFailure("A read-only file must stay unchanged")
        } catch DocumentFileError.readOnly {}
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path)
        do {
            _ = try FileStore.write(Data(), to: target, baseline: next)
            preconditionFailure("An interrupted or empty export must never reach replacement")
        } catch DocumentFileError.invalid {}
        let afterInvalid = try FileStore.read(target)
        precondition(afterInvalid.digest == next)
        try FileManager.default.moveItem(at: target, to: dir.appendingPathComponent("moved.docx"))
        do {
            _ = try FileStore.write(changed, to: target, baseline: next)
            preconditionFailure("A deleted source must not be recreated silently")
        } catch DocumentFileError.changed {}
        print("PASS: replace and readback, external change, uncertain retry, copy, invalid export, read-only source, deleted source")
    }
}
