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

    private func reviewState(_ workspace: Workspace) async throws -> [String: String] {
        try await workspace.editor.view.callAsyncJavaScript("return localProof.reviewState();", arguments: [:], contentWorld: .page) as? [String: String] ?? [:]
    }

    private func waitForState(_ workspace: Workspace, _ key: String, _ expected: String) async throws {
        for _ in 0..<100 {
            if try await reviewState(workspace)[key] == expected { return }
            try await Task.sleep(for: .milliseconds(80))
        }
        throw ProofError("Expected review \(key) “\(expected)”, found \(try await reviewState(workspace)).")
    }

    private func answerReviewerName(_ window: NSWindow, _ button: String, typing name: String? = nil) async throws -> String {
        try await wait({ window.attachedSheet != nil }, for: 10)
        func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
        let views = window.attachedSheet?.contentView.map(descendants) ?? []
        guard let field = views.compactMap({ $0 as? NSTextField }).first(where: \.isEditable),
              let action = views.compactMap({ $0 as? NSButton }).first(where: { $0.title == button }) else {
            throw ProofError("The reviewer name sheet is missing its field or \(button) button.")
        }
        let suggested = field.stringValue
        if let name { field.stringValue = name }
        action.performClick(nil)
        try await wait({ window.attachedSheet == nil }, for: 10)
        return suggested
    }

    private func checkReviewerName(_ workspace: Workspace, _ window: NSWindow) async throws {
        func run(_ script: String) async throws {
            _ = try await workspace.editor.view.callAsyncJavaScript(script, arguments: [:], contentWorld: .page)
        }
        try await run("await localProof.resolveFirstThread();")
        try await run("await localProof.submitReply('First named reply');")
        let suggested = try await answerReviewerName(window, "Cancel")
        try await waitForState(workspace, "status", "Add your reviewer name to post this. Your text is still here.")
        try await waitForState(workspace, "focus", "reply-text")
        guard suggested == NSFullUserName(), UserDefaults.standard.string(forKey: "reviewerName") == nil,
              try await reviewState(workspace)["draft"] == "First named reply" else {
            throw ProofError("Cancelling the reviewer name must keep the draft and save no name.")
        }
        try await run("localProof.suggest();")
        _ = try await answerReviewerName(window, "Cancel")
        try await waitForState(workspace, "mode", "editing")
        try await run("localProof.suggest();")
        _ = try await answerReviewerName(window, "Save Name", typing: "  Avery\u{0B}Quinn\n")
        try await waitForState(workspace, "mode", "suggesting")
        guard UserDefaults.standard.string(forKey: "reviewerName") == "Avery Quinn" else {
            throw ProofError("The reviewer name was not saved.")
        }
        try await run("await localProof.insertSuggestion('Named suggestion');")
        try await run("await localProof.submitReply('First named reply');")
        try await waitForState(workspace, "status", "Reply added.")
        guard let item = NSApp.mainMenu?.items.first?.submenu?.item(withTitle: "Reviewer Name…"),
              let action = item.action, NSApp.sendAction(action, to: item.target, from: item) else {
            throw ProofError("Missing Reviewer Name action.")
        }
        guard try await answerReviewerName(window, "Save Name", typing: "Robin Vale") == "Avery Quinn" else {
            throw ProofError("The reviewer name sheet must show the saved name.")
        }
        try await waitForState(workspace, "reviewer", "Robin Vale")
        try await run("await localProof.submitReply('Second named reply');")
        try await waitForState(workspace, "draft", "")
        try await waitForState(workspace, "status", "Reply added.")
        let snapshot = try await workspace.editor.snapshot()
        try snapshot.bytes.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        FileHandle.standardOutput.write(Data("PASS: the first comment or suggestion asks for a reviewer name, cancelling keeps the draft, and a new name applies to the open document.\n".utf8))
    }

    private func run(_ notification: Notification) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let service = "dev.superdoc.local.workspace-proof." + UUID().uuidString
        defer {
            try? FileManager.default.removeItem(at: root)
            SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service] as CFDictionary)
        }
        UserDefaults.standard.removeObject(forKey: "reviewerName")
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
        workspace.openSample()
        try await wait { workspace.ready && !workspace.busy }
        guard workspace.isReviewExample, workspace.saveTitle == "Save Example…",
              !workspace.canSaveCopySeparately, documentWindow.representedURL == nil else {
            throw ProofError("The bundled example must make its first save explicit.")
        }
        workspace.open(source)
        try await wait { workspace.ready && !workspace.busy }
        guard workspace.saveTitle == "Save", workspace.canSaveCopySeparately,
              documentWindow.representedURL?.resolvingSymlinksInPath() == source.resolvingSymlinksInPath() else {
            throw ProofError("A selected file must offer an in-place save and a separate copy action.")
        }
        let host = workspace.editor
        _ = try await host.view.callAsyncJavaScript("return await localProof.commentOnly();", arguments: [:], contentWorld: .page)
        try await wait { workspace.dirty && (try? store.documents().count) == 1 }
        let checkpoint = try store.documents()
        guard checkpoint.count == 1, workspace.recoveryWarning == nil else {
            throw ProofError("A successful recovery checkpoint must be retained silently.")
        }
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
            throw ProofError("Opening the document and reply changed the native frame from \(windowFrame) to \(documentWindow.frame).")
        }
        FileHandle.standardOutput.write(Data("PASS: opening a document, Review and the draft status preserves the native window frame.\n".utf8))
        let accentMenu = NSApp.mainMenu?.items.first(where: { $0.submenu?.title == "View" })?
            .submenu?.item(withTitle: "Accent")?.submenu
        var toolbarColors: [String] = []
        for (title, accent) in [("Warm Neutral", "neutral"), ("Pine", "pine")] {
            guard let item = accentMenu?.item(withTitle: title), let action = item.action,
                  NSApp.sendAction(action, to: item.target, from: item),
                  UserDefaults.standard.string(forKey: "editorAccent") == accent else {
                throw ProofError("The native Accent menu did not apply its selection.")
            }
            for _ in 0..<50 {
                let color = try await host.view.callAsyncJavaScript("""
                    return document.documentElement.dataset.accent === accent
                        ? getComputedStyle(document.querySelector('#tools')).backgroundColor : null;
                    """, arguments: ["accent": accent], contentWorld: .page) as? String
                if let color { toolbarColors.append(color); break }
                try await Task.sleep(for: .milliseconds(40))
            }
        }
        guard toolbarColors.count == 2, toolbarColors[0] != toolbarColors[1] else {
            throw ProofError("Switching the native accent did not change the editor toolbar color.")
        }
        FileHandle.standardOutput.write(Data("PASS: the native Accent menu persists the choice and visibly changes the open editor.\n".utf8))
        let aboutInfo = AboutInfo()
        guard aboutInfo.editorSDK != "Unavailable", aboutInfo.docxEngine != "Unavailable",
              aboutInfo.lastUpdate == AboutInfo(now: .distantFuture).lastUpdate,
              let about = NSApp.mainMenu?.items.first?.submenu?.item(withTitle: "About SuperDoc Local"),
              let aboutAction = about.action, NSApp.sendAction(aboutAction, to: about.target, from: about) else {
            throw ProofError("Missing About action, editor versions or persisted first launch date.")
        }
        try await wait({ NSApp.orderedWindows.first?.title == "About SuperDoc Local" }, for: 5)
        guard let aboutWindow = NSApp.orderedWindows.first,
              NSApp.sendAction(aboutAction, to: about.target, from: about), NSApp.orderedWindows.first === aboutWindow,
              workspace.ready, workspace.editor === host, workspace.reviewDraftPresent else {
            throw ProofError("Opening About changed the document or its unfinished reply.")
        }
        aboutWindow.close()
        FileHandle.standardOutput.write(Data("PASS: About opens one window with bundled versions and retains the document and reply.\n".utf8))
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
        try await checkReviewerName(workspace, documentWindow)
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
