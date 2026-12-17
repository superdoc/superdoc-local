import CryptoKit
import FileProvider
import Foundation

struct SelectedDocument: Sendable {
    let url: URL
    let data: Data
    let digest: Data
}

enum DocumentFileError: LocalizedError, Equatable {
    case invalid
    case changed
    case sameFile
    case readOnly
    case unconfirmed

    var errorDescription: String? {
        switch self {
        case .invalid: "Choose a Word document (.docx) up to 40 MB."
        case .changed: "The file changed outside SuperDoc Local. Save a Copy to keep your edits."
        case .sameFile: "Choose a different destination for the copy."
        case .readOnly: "This file is read-only. Save a Copy to keep your edits."
        case .unconfirmed: "The write could not be confirmed. Your edits are still open."
        }
    }
}

enum FileStore {
    static let maximumBytes = 40 * 1024 * 1024

    static func openFailureDescription(_ error: Error) -> String {
        var current = error as NSError
        // Providers can wrap their error in a file-coordination error. Inspect
        // only the bounded cause chain, without exposing paths or diagnostics.
        for _ in 0..<5 {
            if current.domain == NSFileProviderErrorDomain {
                switch current.code {
                case NSFileProviderError.serverUnreachable.rawValue:
                    return "This file is not available on this Mac. Resume your file provider, connect to the internet, and download the file in Finder before trying again."
                case NSFileProviderError.notAuthenticated.rawValue:
                    return "Sign in to your file provider and download the file in Finder, then try again."
                default:
                    return "Your file provider could not open this file. Check its status and make the file available in Finder, then try again."
                }
            }
            guard let underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError else { break }
            current = underlying
        }
        return error.localizedDescription
    }

    static func digest(_ bytes: Data) -> Data { Data(SHA256.hash(data: bytes)) }

    static func read(_ url: URL) throws -> SelectedDocument {
        try checkExtension(url)
        return try scoped(url) {
            var error: NSError?
            var result: Result<SelectedDocument, Error> = .failure(DocumentFileError.unconfirmed)
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { file in
                result = Result {
                    let bytes = try readBytes(file)
                    return SelectedDocument(url: url, data: bytes, digest: digest(bytes))
                }
            }
            if let error { throw error }
            return try result.get()
        }
    }

    /// Replaces a file only if the source still matches the open revision or a prior
    /// write whose outcome was uncertain. A nil baseline permits a new destination.
    static func write(_ data: Data, to url: URL, baseline: Data?, previousWrite: Data? = nil,
                      excluding source: URL? = nil) throws -> Data {
        try checkExtension(url)
        try validate(data)
        let newDigest = digest(data)
        return try scoped(url) {
            var error: NSError?
            var result: Result<Data, Error> = .failure(DocumentFileError.unconfirmed)
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &error) { destination in
                result = Result {
                    if let source, sameFile(source, destination) { throw DocumentFileError.sameFile }
                    if FileManager.default.fileExists(atPath: destination.path) {
                        let found = digest(try readBytes(destination))
                        guard found == baseline || found == previousWrite else { throw DocumentFileError.changed }
                        if found == newDigest { return found }
                        let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
                        let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue
                        let immutable = (attributes[.immutable] as? NSNumber)?.boolValue
                        guard let mode, mode & 0o222 != 0, immutable != true,
                              FileManager.default.isWritableFile(atPath: destination.path) else {
                            throw DocumentFileError.readOnly
                        }
                    } else if baseline != nil {
                        throw DocumentFileError.changed
                    }
                    try data.write(to: destination, options: .atomic)
                    guard try digest(readBytes(destination)) == newDigest else { throw DocumentFileError.unconfirmed }
                    return newDigest
                }
            }
            if let error { throw error }
            return try result.get()
        }
    }

    private static func sameFile(_ left: URL, _ right: URL) -> Bool {
        if left.resolvingSymlinksInPath().standardizedFileURL == right.resolvingSymlinksInPath().standardizedFileURL {
            return true
        }
        guard let a = try? left.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
              let b = try? right.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier else { return false }
        return a.isEqual(b)
    }

    private static func scoped<T>(_ url: URL, operation: () throws -> T) rethrows -> T {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try operation()
    }

    private static func checkExtension(_ url: URL) throws {
        guard url.isFileURL, url.pathExtension.lowercased() == "docx" else { throw DocumentFileError.invalid }
    }

    private static func readBytes(_ url: URL) throws -> Data {
        let metadata = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard metadata.isRegularFile == true, let size = metadata.fileSize, size > 0, size <= maximumBytes else {
            throw DocumentFileError.invalid
        }
        let stream = try FileHandle(forReadingFrom: url)
        defer { try? stream.close() }
        let bytes = try stream.read(upToCount: maximumBytes + 1) ?? Data()
        try validate(bytes)
        return bytes
    }

    private static func validate(_ data: Data) throws {
        guard (4...maximumBytes).contains(data.count), data.starts(with: [0x50, 0x4b, 0x03, 0x04]) else {
            throw DocumentFileError.invalid
        }
    }
}
