import AppKit
import Foundation
import UniformTypeIdentifiers
import WebKit

struct ExportedDocument {
    let bytes: Data
    let version: String
}

@MainActor
final class EditorWebView: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let view: WKWebView
    var onMessage: ((String, [String: Any]) -> Void)?
    var canChooseImage: () -> Bool = { false }
    private var pending: SelectedDocument?
    private var startupURL: URL?
    private var snapshotTask: Task<ExportedDocument, Error>?
    private var appearance = "system"
    private var accent = "neutral"
    private var reviewer = ""
    private var editorBooted = false

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        #if os(macOS)
        configuration.preferences.tabFocusesLinks = true
        #endif
        view = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        configuration.userContentController.add(WeakMessageHandler(self), name: "localEditor")
        view.navigationDelegate = self
        view.uiDelegate = self
        #if os(macOS)
        view.allowsMagnification = true
        #endif
    }

    func load(_ document: SelectedDocument) throws {
        guard let url = Bundle.main.url(forResource: "editor", withExtension: "html") else {
            throw CocoaError(.fileNoSuchFile)
        }
        pending = document
        editorBooted = false
        Task {
            do {
                guard let rules = try await WKContentRuleListStore.default().compileContentRuleList(
                    forIdentifier: "SuperDocLocalBlockRemote", encodedContentRuleList: Self.remoteRules) else {
                    throw CocoaError(.featureUnsupported)
                }
                view.configuration.userContentController.add(rules)
                startupURL = url
                view.loadFileURL(url, allowingReadAccessTo: url)
            } catch {
                pending = nil
                onMessage?("error", ["message": "Could not establish the editor’s offline policy."])
            }
        }
    }

    func applyAppearance(_ appearance: String, accent: String) {
        self.appearance = appearance
        self.accent = accent
        guard editorBooted else { return }
        Task { try? await sendAppearance() }
    }

    private func sendAppearance() async throws {
        _ = try await view.callAsyncJavaScript("localEditor.applyAppearance(appearance, accent);",
            arguments: ["appearance": appearance, "accent": accent], contentWorld: .page)
    }

    func applyReviewer(_ name: String) {
        reviewer = name
        guard editorBooted else { return }
        Task { try? await sendReviewer() }
    }

    private func sendReviewer() async throws {
        _ = try await view.callAsyncJavaScript("await localEditor.setReviewer(name);",
            arguments: ["name": reviewer], contentWorld: .page)
    }

    // Crafted from a fixed list, so it cannot include document metadata.
    // WebKit requires the macOS network-client entitlement to launch its helpers.
    private static let remoteRules = """
    [
      {"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}}
    ]
    """

    func snapshot() async throws -> ExportedDocument {
        if let snapshotTask { return try await snapshotTask.value }
        let task = Task { @MainActor in try await self.exportSnapshot() }
        snapshotTask = task
        defer { snapshotTask = nil }
        return try await task.value
    }

    private func exportSnapshot() async throws -> ExportedDocument {
        let result = try await view.callAsyncJavaScript("return await localEditor.snapshot();", arguments: [:], contentWorld: .page)
        guard let values = result as? [String: String], let encoded = values["data"],
              let bytes = Data(base64Encoded: encoded), let version = values["version"] else {
            throw DocumentFileError.unconfirmed
        }
        return ExportedDocument(bytes: bytes, version: version)
    }

    func version() async throws -> String {
        guard let version = try await view.callAsyncJavaScript("return await localEditor.version();", arguments: [:], contentWorld: .page) as? String else {
            throw DocumentFileError.unconfirmed
        }
        return version
    }

    func showReview() async throws {
        _ = try await view.callAsyncJavaScript("localEditor.showReview();", arguments: [:], contentWorld: .page)
    }

    func discardReviewDrafts() async throws {
        _ = try await view.callAsyncJavaScript("localEditor.discardReviewDrafts();", arguments: [:], contentWorld: .page)
    }

    func toggleReview() async throws {
        _ = try await view.callAsyncJavaScript("localEditor.toggleReview();", arguments: [:], contentWorld: .page)
    }

    func confirm(_ version: String) async throws -> Bool {
        try await view.callAsyncJavaScript("return localEditor.confirm(version);", arguments: ["version": version], contentWorld: .page) as? Bool == true
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigation: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        let isInitial = startupURL != nil && navigation.targetFrame?.isMainFrame == true
            && navigation.request.url == startupURL
        decisionHandler(isInitial ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void) {
        guard webView === view, frame.isMainFrame, editorBooted, canChooseImage(),
              let window = view.window, window.attachedSheet == nil else {
            completionHandler(nil)
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Insert Image"
        panel.prompt = "Insert"
        panel.allowedContentTypes = [.png, .jpeg]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { [weak self, weak window] result in
            guard result == .OK, let self, let window, self.view.window === window,
                  self.editorBooted, self.canChooseImage(), let url = panel.url else {
                completionHandler(nil)
                return
            }
            completionHandler([url])
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pending = nil
        editorBooted = false
        onMessage?("terminated", [:])
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        onMessage?("error", ["message": "The editor could not start."])
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        if type == "booted", let document = pending {
            startupURL = nil
            pending = nil
            Task {
                do {
                    editorBooted = true
                    try await sendAppearance()
                    try await sendReviewer()
                    _ = try await view.callAsyncJavaScript("localEditor.open(base64, name);",
                        arguments: ["base64": document.data.base64EncodedString(), "name": document.url.lastPathComponent],
                        contentWorld: .page)
                } catch {
                    onMessage?("error", ["message": "The file could not be passed to the editor."])
                }
            }
            return
        }
        onMessage?(type, body)
    }
}

@MainActor
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: EditorWebView?
    init(_ target: EditorWebView) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
