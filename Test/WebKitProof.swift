import AppKit
import Foundation
import WebKit

private func proofLog(_ message: String) {
    FileHandle.standardOutput.write(Data((message + "\n").utf8))
}

@MainActor
final class Proof: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var host: EditorWebView?
    private var opened = false
    private var failure: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            do {
                try await run()
                exit(0)
            } catch {
                FileHandle.standardError.write(Data(("FAIL: " + error.localizedDescription + " " + String(describing: (error as NSError).userInfo) + "\n").utf8))
                exit(1)
            }
        }
    }

    private func run() async throws {
        guard let fixture = Bundle.main.url(forResource: "Review with image", withExtension: "docx"),
              let destinationPath = CommandLine.arguments.dropFirst().first else { throw CocoaError(.fileNoSuchFile) }
        let destination = URL(fileURLWithPath: destinationPath)
        let initial = try FileStore.read(fixture)
        _ = try FileStore.write(initial.data, to: destination, baseline: nil)
        let selected = try FileStore.read(destination)
        if ProcessInfo.processInfo.environment["SUPERDOC_LOCAL_STRESS"] == "1" {
            let start = ContinuousClock.now
            let host = try await open(selected)
            let result = try await invoke("return await localProof.customReview(100);", host)
            guard result["bubbles"] as? Int == 0, result["continuousScroll"] as? Bool == true, (result["mounted"] as? Int ?? 999) <= 50,
                  ["draftRetained", "themeRetained", "paletteVisible", "toolbarAnchored", "stableComposer", "composerReachable", "contained"].allSatisfy({ result[$0] as? Bool == true }) else {
                throw ProofError("Dense custom review regression failed: " + String(describing: result))
            }
            proofLog("PASS: dense continuous review rows=\(result["mounted"] ?? "?") comments=\(result["comments"] ?? "?") revisions=\(result["revisions"] ?? "?") elapsed=\(start.duration(to: .now)) scrollScriptMsIncludingWaits=\(result["scrollScriptMs"] ?? "?")")
            if ProcessInfo.processInfo.environment["SUPERDOC_LOCAL_PRIVATE_STRESS"] != "1" {
                _ = try await invoke("return await localProof.storyDecision();", host)
                let snapshot = try await host.snapshot()
                _ = try FileStore.write(snapshot.bytes, to: destination, baseline: selected.digest)
            }
            try await showReviewForCapture(host)
            let png = try await host.view.takeSnapshot(configuration: nil)
            if let tiff = png.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff), let bytes = bitmap.representation(using: .png, properties: [:]) {
                try bytes.write(to: URL(fileURLWithPath: destinationPath + ".stress.png"))
            }
            return
        }
        for (width, zoom, appearance) in [
            (900.0, 75, NSAppearance.Name.aqua), (1120.0, 100, .aqua),
            (1440.0, 125, .darkAqua), (1120.0, 200, .darkAqua)
        ] {
            let reviewHost = try await open(selected)
            window?.appearance = NSAppearance(named: appearance)
            reviewHost.view.appearance = NSAppearance(named: appearance)
            window?.setContentSize(NSSize(width: width, height: 650))
            try await Task.sleep(for: .milliseconds(250))
            let panel = try await invoke("return await localProof.customReview(\(zoom));", reviewHost)
            proofLog("Custom review at \(width) / \(zoom)%: \(panel)")
            guard ["opened", "stableComposer", "draftRetained", "themeRetained", "paletteVisible", "toolbarAnchored", "composerReachable", "contained", "closed", "headerReachable", "continuousScroll"].allSatisfy({ panel[$0] as? Bool == true }),
                  panel["bubbles"] as? Int == 0, (panel["mounted"] as? Int ?? 999) <= 50 else {
                throw ProofError("Custom review lost its composer, draft, bounds, focus or exclusive ownership.")
            }
            try await showReviewForCapture(reviewHost)
            let image = try await reviewHost.view.takeSnapshot(configuration: nil)
            if let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
               let png = bitmap.representation(using: .png, properties: [:]) {
                try png.write(to: URL(fileURLWithPath: destinationPath + ".review-\(Int(width))-\(zoom).png"))
            }
        }
        proofLog("PASS: custom review only, bounded rows/actions, draft retention, stable focus and composer at four zoom/size combinations.")
        let failuresHost = try await open(selected)
        let failures = try await invoke("return await localProof.reviewFailures();", failuresHost)
        guard ["pending", "retained", "serialized", "isolated"].allSatisfy({ failures[$0] as? Bool == true }) else {
            throw ProofError("Failed reply, serialization or late-result isolation regressed: " + String(describing: failures))
        }
        let creationHost = try await open(selected)
        let creation = try await invoke("return await localProof.createResolve();", creationHost)
        guard ["created", "resolved", "reopened"].allSatisfy({ creation[$0] as? Bool == true }) else { throw ProofError("Comment creation or lifecycle failed.") }
        proofLog("PASS: captured-selection comment creation, resolve/reopen, injected refused reply recovery, duplicate-submit guard and obsolete-result isolation.")
        let commentHost = try await open(selected)
        let commentOnly = try await invoke("return await localProof.commentOnly();", commentHost)
        guard ["success", "changed", "dirty", "refusesEarlier"].allSatisfy({ commentOnly[$0] as? Bool == true }) else {
            throw ProofError("A comment-only edit must dirty a clean document and reject its earlier save revision.")
        }
        let commentSnapshot = try await commentHost.snapshot()
        guard try await commentHost.confirm(commentSnapshot.version) else {
            throw ProofError("A current comment-only save could not become clean.")
        }
        proofLog("PASS: comment-only dirty state, revision protection and clean confirmation.")
        let host = try await open(selected)
        let images = try await invoke("return await localProof.imageInput();", host)
        guard images["validated"] as? Bool == true else { throw ProofError("Local image validation failed.") }
        proofLog("PASS: PNG and JPEG convert to local image data and damaged files are rejected.")
        let before = try await invoke("return await localProof.inspect();", host)
        proofLog("Initial review state: \(before)")
        guard before["comments"] as? Int == 1, (before["revisions"] as? Int ?? 0) >= 3 else { throw ProofError("Missing original review state.") }
        for (width, appearance) in [(620.0, NSAppearance.Name.darkAqua), (620.0, .aqua), (1280.0, .darkAqua), (1280.0, .aqua)] {
            window?.appearance = NSAppearance(named: appearance)
            host.view.appearance = NSAppearance(named: appearance)
            window?.setContentSize(NSSize(width: width, height: 720))
            try await Task.sleep(for: .milliseconds(350))
            let layout = try await invoke("return localProof.layout();", host)
            guard layout["width"] as? Int == Int(width), layout["dark"] as? Bool == (appearance == .darkAqua),
                  layout["reviewVisible"] as? Bool == true, layout["overlap"] as? Bool == false else {
                throw ProofError("The toolbar overlap or appearance check failed: " + String(describing: layout))
            }
        }
        proofLog("PASS: non-overlapping toolbar at minimum and wide window sizes in light and dark appearances.")
        let outcome = try await invoke("return await localProof.review();", host)
        for operation in ["reply", "accepted", "rejected"] {
            guard let result = outcome[operation] as? [String: Any], result["success"] as? Bool == true else {
                throw ProofError("Review operation failed: " + operation)
            }
        }
        guard outcome["laterReplyVersionChanged"] as? Bool == true,
              outcome["staleSaveRefused"] as? Bool == true else {
            throw ProofError("Later replies must refresh recovery and prevent stale save confirmation.")
        }
        proofLog("PASS: later reply advances recovery version; stale save leaves newer edits dirty.")
        let snapshot = try await host.snapshot()
        _ = try FileStore.write(snapshot.bytes, to: destination, baseline: selected.digest)
        let clean = try await host.confirm(snapshot.version)
        guard clean else { throw ProofError("Saved revision did not become clean.") }
        let reopened = try await open(FileStore.read(destination))
        let after = try await invoke("return await localProof.inspect();", reopened)
        proofLog("Reopened review state: \(after)")
        guard after["comments"] as? Int == 2,
              let first = before["revisions"] as? Int, let last = after["revisions"] as? Int,
              last > 0, last < first else { throw ProofError("The exported review state did not round trip.") }
        let network = try await invoke("return { violations: await localProof.checkBlockedNetwork() };", reopened)
        guard let events = network["violations"] as? [[String: String]],
              events.contains(where: { $0["directive"] == "connect-src" && ($0["blocked"]?.contains("network-probe.invalid") ?? false) }) else {
            throw ProofError("Missing CSP rejection for the control request.")
        }
        let damaged = SelectedDocument(url: fixture, data: Data([0x50, 0x4b, 0x03, 0x04, 0]), digest: Data())
        do {
            _ = try await open(damaged)
            throw ProofError("A damaged Word archive was accepted.")
        } catch {
            guard error.localizedDescription.contains("damaged or incomplete") else { throw error }
        }
        proofLog("PASS: malformed Word archive fails with a readable recovery message.")
        if CommandLine.arguments.count > 2 {
            let word = try await open(FileStore.read(URL(fileURLWithPath: CommandLine.arguments[2])))
            let returned = try await invoke("return await localProof.inspect();", word)
            guard returned["comments"] as? Int == 2, returned["revisions"] as? Int == 1 else {
                throw ProofError("The Word-resaved review state did not round trip.")
            }
            proofLog("PASS: Word-resaved DOCX reopened with both comments and the remaining revision.")
        }
        proofLog("PASS: WKWebView round trip, coordinated same-file save, reopen and blocked network control")
    }

    private func open(_ file: SelectedDocument) async throws -> EditorWebView {
        opened = false
        failure = nil
        let host = EditorWebView()
        self.host = host
        host.applyReviewer("Synthetic reviewer")
        host.onMessage = { [weak self] type, message in
            if type == "ready" { self?.opened = true }
            if type == "error" { self?.failure = message["message"] as? String ?? "Editor error" }
        }
        if window == nil {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1024, height: 720),
                              styleMask: [.titled], backing: .buffered, defer: false)
        }
        window?.contentView = host.view
        window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        let visibilityDeadline = ContinuousClock.now + .seconds(5)
        while window?.occlusionState.contains(.visible) != true && ContinuousClock.now < visibilityDeadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard window?.occlusionState.contains(.visible) == true else {
            throw ProofError("The native proof window is hidden. Unlock the Mac and keep the verification window visible, then retry.")
        }
        try host.load(file)
        let deadline = ContinuousClock.now + .seconds(90)
        while !opened && failure == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(80))
        }
        guard opened else { throw ProofError(failure ?? "Editor boot timed out.") }
        return host
    }

    private func showReviewForCapture(_ host: EditorWebView) async throws {
        let result = try await invoke("return await localProof.captureReview();", host)
        guard result["open"] as? Bool == true else { throw ProofError("Review capture must show the open panel.") }
    }

    private func invoke(_ script: String, _ host: EditorWebView) async throws -> [String: Any] {
        guard let result = try await host.view.callAsyncJavaScript(script, arguments: [:], contentWorld: .page) as? [String: Any] else {
            throw ProofError("Unexpected editor result.")
        }
        return result
    }
}

struct ProofError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@main
struct Entry {
    @MainActor static func main() {
        DispatchQueue.global().asyncAfter(deadline: .now() + 300) {
            FileHandle.standardError.write(Data("FAIL: WebKit verification did not finish within 300 seconds.\n".utf8))
            exit(1)
        }
        let app = NSApplication.shared
        let proof = Proof()
        app.delegate = proof
        app.setActivationPolicy(.regular)
        app.run()
    }
}
