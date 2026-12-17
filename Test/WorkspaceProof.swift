import AppKit
import Foundation
import Security
import WebKit

// Uses the real native workspace and editor. Recovery storage and Keychain
// service are isolated from the user's app and removed after the proof.
@MainActor
final class WorkspaceProof: NSObject, NSApplicationDelegate {
    private var workspace: Workspace?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            do {
                try await run(notification)
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("FAIL: native workspace recovery: \(error.localizedDescription) \((error as NSError).userInfo)\n".utf8))
                exit(1)
            }
        }
    }

    private func wait(_ condition: () -> Bool, for seconds: Int = 30) async throws {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(80)) }
        guard condition() else { throw ProofError("Native workspace did not reach the expected state.") }
    }

    private func run(_ notification: Notification) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let service = "dev.superdoc.local.workspace-proof." + UUID().uuidString
        defer {
            try? FileManager.default.removeItem(at: root)
            SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service] as CFDictionary)
        }
        let store = try RecoveryStore(directory: root, keyService: service)
        let workspace = Workspace(recoveryStore: store)
        self.workspace = workspace
        workspace.applicationDidFinishLaunching(notification)
        guard let documentWindow = NSApp.orderedWindows.first else { throw ProofError("Missing native document window.") }
        let windowFrame = documentWindow.frame
        guard let fixture = Bundle.main.url(forResource: "Review example", withExtension: "docx") else {
            throw ProofError("Missing synthetic native fixture.")
        }
        let source = root.appendingPathComponent("source.docx")
        try FileManager.default.copyItem(at: fixture, to: source)
        let original = try FileStore.read(source).digest
        workspace.open(source)
        try await wait { workspace.ready && !workspace.busy }
        let host = workspace.editor
        _ = try await host.view.callAsyncJavaScript("return await localProof.commentOnly();", arguments: [:], contentWorld: .page)
        try await wait { workspace.dirty && workspace.recoveryStatus == "Recovery copy secured" }
        let checkpoint = try store.documents()
        guard checkpoint.count == 1 else { throw ProofError("Missing secured recovery checkpoint.") }
        _ = try await host.view.callAsyncJavaScript("""
            localEditor.showReview();
            document.querySelector('#comments-tab').click();
            for (let i = 0; i < 50 && !document.querySelector('#review-list .review-card'); i++) {
                await new Promise(resolve => setTimeout(resolve, 40));
            }
            const card = document.querySelector('#review-list .review-card');
            if (!card) throw new Error('Review row did not appear after the viewport was measured.');
            card.click();
            const input = document.querySelector('#reply-text');
            input.value = 'Unposted crash proof draft';
            input.dispatchEvent(new Event('input', { bubbles: true }));
            """, arguments: [:], contentWorld: .page)
        try await wait { workspace.reviewDraftPresent }
        guard documentWindow.frame == windowFrame else {
            throw ProofError("Opening the document and reply changed the native window frame.")
        }
        FileHandle.standardOutput.write(Data("PASS: opening a document, Review and the draft status preserves the native window frame.\n".utf8))
        let updateWindow = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 400, height: 220),
                                    styleMask: [.titled], backing: .buffered, defer: false)
        updateWindow.isReleasedWhenClosed = false
        updateWindow.title = "Synthetic update window"
        updateWindow.makeKeyAndOrderFront(nil)
        try await wait({ NSApp.orderedWindows.first === updateWindow }, for: 5)
        workspace.returnToReview()
        try await wait({ NSApp.orderedWindows.first === host.view.window }, for: 5)
        var focusedDraft = false
        for _ in 0..<50 {
            focusedDraft = (try await host.view.callAsyncJavaScript("return document.activeElement.id === 'reply-text' && document.activeElement.value === 'Unposted crash proof draft';", arguments: [:], contentWorld: .page) as? Bool) == true
            if focusedDraft { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        updateWindow.close()
        guard focusedDraft else { throw ProofError("Returning from the update window lost the reply draft or composer focus.") }
        FileHandle.standardOutput.write(Data("PASS: Return to Review raises the document above a second native window and focuses the retained draft.\n".utf8))
        _ = try await host.view.callAsyncJavaScript("""
            localEditor.snapshot = async () => {
                await new Promise(resolve => setTimeout(resolve, 200));
                throw new Error('Synthetic export interrupted by termination');
            };
            """, arguments: [:], contentWorld: .page)
        workspace.save()
        guard workspace.busy else { throw ProofError("Save did not enter its pending state.") }
        // Deterministic delegate delivery tests the production native boundary.
        // A separate packaged-app check terminates the actual WebContent PID.
        host.webViewWebContentProcessDidTerminate(host.view)
        host.onMessage?("reviewDraft", ["present": true])
        host.onMessage?("dirty", ["dirty": true])
        try await wait { !workspace.busy }
        guard !workspace.ready, !workspace.reviewDraftPresent, !workspace.dirty,
              workspace.canRecover, workspace.problem?.contains("Unposted reply text could not be recovered") == true else {
            throw ProofError("A terminated editor retained an unavailable reply or hid the recovery action.")
        }
        guard try FileStore.read(source).digest == original else {
            throw ProofError("An interrupted export changed the saved source.")
        }
        let retained = try store.documents()
        guard retained.count == 1, retained[0].bytes == checkpoint[0].bytes else {
            throw ProofError("Editor termination removed or changed its recovery checkpoint.")
        }
        workspace.openSample()
        try await wait { workspace.ready && !workspace.busy }
        guard workspace.editor !== host, !workspace.reviewDraftPresent else {
            throw ProofError("A closed editor blocked opening its replacement.")
        }
        let afterReplacement = try store.documents()
        guard afterReplacement.count == 1, afterReplacement[0].bytes == checkpoint[0].bytes else {
            throw ProofError("Opening another document deleted the unrecovered checkpoint.")
        }
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        try retained[0].bytes.write(to: output)
        FileHandle.standardOutput.write(Data("PASS: native termination during Save rejects late messages, clears unavailable drafts, retains the checkpoint through replacement and preserves the saved source.\n".utf8))
    }
}

struct ProofError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@main
struct WorkspaceProofEntry {
    @MainActor static func main() {
        DispatchQueue.global().asyncAfter(deadline: .now() + 90) {
            FileHandle.standardError.write(Data("FAIL: native workspace proof timed out.\n".utf8))
            exit(1)
        }
        let app = NSApplication.shared
        let proof = WorkspaceProof()
        app.delegate = proof
        app.setActivationPolicy(.regular)
        app.run()
    }
}
