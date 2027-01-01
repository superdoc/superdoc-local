import AppKit
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

private let wordType = UTType(filenameExtension: "docx")!

@MainActor
final class Workspace: NSObject, ObservableObject, NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate {
    @Published var editor = EditorWebView()
    @Published private(set) var pendingEditor: EditorWebView?
    @Published private(set) var opening = false
    @Published private(set) var problem: String? {
        didSet { if let problem, problem != oldValue { announce(problem) } }
    }
    @Published var imageProblem: String? {
        didSet { if let imageProblem, imageProblem != oldValue { announce(imageProblem) } }
    }
    @Published private(set) var canRetryOpen = false
    @Published private(set) var canRecover = false
    @Published var name = ""
    @Published private(set) var accent = LocalAccent(rawValue: UserDefaults.standard.string(forKey: "editorAccent") ?? "") ?? .neutral
    private var appearance = LocalAppearance(rawValue: UserDefaults.standard.string(forKey: "editorAppearance") ?? "") ?? .system
    private var reviewerName = UserDefaults.standard.string(forKey: "reviewerName") ?? ""
    private weak var saveReviewerName: NSButton?
    @Published var status = "" {
        didSet {
            if status != oldValue, status == "Saved" || status.hasPrefix("Copy saved") || status.hasPrefix("Recovered edits") {
                announce(status)
            }
        }
    }
    @Published var reviewDraftPresent = false
    @Published var dirty = false
    @Published var ready = false {
        didSet { updateSaveMenu() }
    }
    @Published var busy = false
    private var lastOpen: (() -> Void)?
    private var openingID: UUID?
    private var source: URL? {
        didSet { updateSaveMenu() }
    }
    private var baseline: Data?
    private var uncertain: Data?
    private var saving = false
    private var launchFile: URL?
    private var updates: UpdateController?
    private var recoveryID = UUID()
    private var recoveredNeedsSave = false
    private var recoveryTask: Task<Void, Never>?
    private var checkpointVersion: String?
    private var recoveryStore: RecoveryStore?
    private var recoveryLookupID: UUID?
    private var recoveryKey: SymmetricKey?
    private var keyLoadStarted: Date?
    private var keyRetryAfter = Date.distantPast
    private var keyFailure: String?
    private var recoveryEnabled: Bool { !UserDefaults.standard.bool(forKey: "recoveryDisabled") }
    @Published private(set) var recoveryWarning: String? {
        didSet {
            if let recoveryWarning, recoveryWarning != oldValue, dirty { announce(recoveryWarning) }
        }
    }
    var isReviewExample: Bool { ready && source == nil && !recoveredNeedsSave }
    var canSaveCopySeparately: Bool { ready && source != nil }
    var saveTitle: String {
        if isReviewExample { return "Save Example…" }
        return ready && source == nil ? "Save a Copy…" : "Save"
    }

    private var window: NSWindow?
    private weak var saveMenuItem: NSMenuItem?
    private weak var copyMenuItem: NSMenuItem?
    private var aboutWindow: NSWindow?
    private let aboutInfo = AboutInfo()

    init(recoveryStore: RecoveryStore? = nil) {
        self.recoveryStore = recoveryStore
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let iconURL = Bundle.main.url(forResource: "Local", withExtension: "icns"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 800),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "SuperDoc Local"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 620, height: 480)
        // The AppKit window owns its size as WebKit, status banners and Review change.
        let content = NSHostingView(rootView: WorkspaceView(workspace: self))
        content.sizingOptions = []
        window.contentView = content
        window.delegate = self
        self.window = window
        NSApp.appearance = appearance.native
        updates = UpdateController()
        updates?.prepareInstallation = { [weak self] install in
            self?.confirmLeaving(install)
        }
        installMenu()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        if recoveryStore == nil {
            do { recoveryStore = try RecoveryStore() }
            catch { recoveryWarning = "Recovery is unavailable. Save your edits to a Word file." }
        }
        recoveryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self else { return }
                await self.checkpoint()
            }
        }
        if let file = launchFile { open(file) }
        else { offerRecovery(automatic: true) }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if window == nil { launchFile = url } else { open(url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !busy else { return false }
        guard dirty || reviewDraftPresent else { return true }
        confirmLeaving { [weak sender] in sender?.performClose(nil) }
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !busy else { return .terminateCancel }
        guard dirty || reviewDraftPresent else { return .terminateNow }
        confirmLeaving { [weak sender] in
            Task { sender?.terminate(nil) }
        }
        return .terminateCancel
    }

    private func confirmLeaving(_ proceed: @escaping () -> Void, clearDirty: Bool = true) {
        guard !busy else { return }
        if reviewDraftPresent {
            let draft = NSAlert()
            draft.messageText = "You have an unfinished reply"
            draft.informativeText = "Return to Review to post it, or discard the draft before leaving. Unposted text is not included in the Word file or crash recovery."
            draft.addButton(withTitle: "Return to Review").keyEquivalent = "\u{1b}"
            draft.addButton(withTitle: "Discard Draft")
            if draft.runModal() == .alertSecondButtonReturn {
                Task { [weak self] in
                    guard let self else { return }
                    do {
                        try await self.editor.discardReviewDrafts()
                        self.reviewDraftPresent = false
                        self.confirmLeaving(proceed, clearDirty: clearDirty)
                    } catch { self.problem = "Could not discard the draft. Return to Review and try again." }
                }
            } else { returnToReview() }
            return
        }
        guard dirty else { proceed(); return }
        let alert = NSAlert()
        alert.messageText = "Save your changes?"
        alert.informativeText = "Save your edits before leaving this document."
        alert.addButton(withTitle: saveTitle)
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Discard Changes").keyEquivalent = ""
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let source {
                persist(to: source, copy: false, then: proceed)
            } else {
                chooseCopy(savingExample: isReviewExample, then: proceed)
            }
        case .alertThirdButtonReturn:
            if clearDirty { clearCheckpoint(); isDirty(false) }
            Task { proceed() }
        default: window?.makeKeyAndOrderFront(nil)
        }
    }

    func returnToReview() {
        window?.makeKeyAndOrderFront(nil)
        Task { try? await editor.showReview() }
    }

    @objc func chooseFile() {
        guard !busy, let window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.title = "Open a Word Document"
        panel.allowedContentTypes = [wordType]
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { [weak self] result in
            if result == .OK, let url = panel.url { self?.open(url) }
        }
    }

    @objc func openSample() {
        guard let url = Bundle.main.url(forResource: "Review example", withExtension: "docx") else { return }
        open(url, sample: true)
    }

    func open(_ url: URL, sample: Bool = false) {
        confirmLeaving({ [weak self] in self?.loadCandidate(url, sample: sample) }, clearDirty: false)
    }

    func retryOpen() { lastOpen?() }

    private func loadCandidate(_ url: URL, sample: Bool, recovered: RecoveryDocument? = nil) {
        guard !busy else { return }
        lastOpen = { [weak self] in self?.open(url, sample: sample) }
        recoveryLookupID = nil
        opening = true
        busy = true
        let attempt = UUID()
        openingID = attempt
        problem = nil
        imageProblem = nil
        canRetryOpen = false
        window?.makeFirstResponder(nil)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(35))
            guard let self, self.openingID == attempt else { return }
            self.failOpen("The file took too long to open. Check that it is available on this Mac and try again.")
        }
        Task { [self] in
            do {
                let file: SelectedDocument
                if let recovered {
                    file = SelectedDocument(url: url, data: recovered.bytes, digest: FileStore.digest(recovered.bytes))
                } else {
                    file = try await Task.detached(priority: .userInitiated) { try FileStore.read(url) }.value
                }
                guard openingID == attempt else { return }
                let next = EditorWebView()
                next.canChooseImage = { [weak self, weak next] in
                    guard let self, let next else { return false }
                    return self.ready && !self.busy && self.editor === next
                }
                next.applyAppearance(appearance.rawValue, accent: accent.rawValue)
                next.applyReviewer(reviewerName)
                pendingEditor = next
                next.onMessage = { [weak self, weak next] type, message in
                    guard let self, let next, self.pendingEditor === next else { return }
                    switch type {
                    case "ready":
                        if self.recoveryID != recovered?.id { self.clearCheckpoint() }
                        self.recoveryID = recovered?.id ?? UUID()
                        self.checkpointVersion = nil
                        self.recoveredNeedsSave = recovered != nil
                        self.reviewDraftPresent = false
                        self.editor = next
                        self.canRecover = false
                        self.pendingEditor = nil
                        self.source = sample ? nil : file.url
                        self.baseline = sample ? nil : file.digest
                        self.uncertain = nil
                        self.name = file.url.lastPathComponent
                        self.window?.title = self.name
                        self.window?.representedURL = self.source
                        self.isDirty(false)
                        self.opening = false
                        self.openingID = nil
                        self.lastOpen = nil
                        next.onMessage = { [weak self] in self?.receive($0, $1) }
                        self.receive(type, message)
                        if recovered != nil {
                            self.isDirty(true)
                            self.status = "Recovered edits. Save a Copy to keep them."
                        }
                    case "error", "terminated":
                        self.failOpen(message["message"] as? String ?? "The editor could not open this file.")
                    default: break
                    }
                }
                try next.load(file)
            } catch {
                if openingID == attempt { failOpen(FileStore.openFailureDescription(error)) }
            }
        }
    }

    private func failOpen(_ message: String) {
        openingID = nil
        pendingEditor = nil
        busy = false
        opening = false
        canRetryOpen = true
        problem = message
    }

    @objc func save() {
        guard ready, !busy else { return }
        guard let source else { chooseCopy(savingExample: isReviewExample); return }
        persist(to: source, copy: false)
    }

    @objc func saveCopy() { chooseCopy() }

    private func chooseCopy(savingExample: Bool = false, then: (() -> Void)? = nil) {
        guard ready, !busy, let window, window.attachedSheet == nil else { return }
        let panel = NSSavePanel()
        panel.title = savingExample ? "Save Review Example" : "Save a Copy"
        panel.message = savingExample ? "Choose where to save the review example. Future saves will update this file." : nil
        panel.allowedContentTypes = [wordType]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = savingExample ? "Review example.docx" :
            URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent + " copy.docx"
        let host = editor
        panel.beginSheetModal(for: window) { [weak self, weak host] result in
            guard result == .OK, let self, let host, self.editor === host, let url = panel.url else { return }
            self.persist(to: url, copy: true, then: then)
        }
    }

    private func persist(to url: URL, copy: Bool, then: (() -> Void)? = nil) {
        guard ready, !busy else { return }
        busy = true
        saving = true
        status = "Saving…"
        problem = nil
        canRetryOpen = false
        Task {
            var canContinue = false
            defer {
                busy = false
                saving = false
                if canContinue { then?() }
            }
            var wrote = false
            do {
                let destinationVersion = try await Task.detached(priority: .userInitiated) {
                    copy && FileManager.default.fileExists(atPath: url.path) ? try FileStore.read(url).digest : nil
                }.value
                let snapshot = try await editor.snapshot()
                attemptedWrite = copy ? nil : FileStore.digest(snapshot.bytes)
                let expected = baseline
                let previousAttempt = uncertain
                let original = source
                let saved = try await Task.detached(priority: .userInitiated) {
                    try FileStore.write(snapshot.bytes, to: url, baseline: copy ? destinationVersion : expected,
                                               previousWrite: copy ? nil : previousAttempt, excluding: copy ? original : nil)
                }.value
                wrote = true
                if !copy || original == nil {
                    source = url
                    baseline = saved
                    uncertain = nil
                    name = url.lastPathComponent
                    window?.title = name
                    window?.representedURL = url
                    let clean = try await editor.confirm(snapshot.version)
                    if clean { recoveredNeedsSave = false }
                    isDirty(!clean)
                    if clean { clearCheckpoint() }
                    canContinue = clean
                    status = clean ? "Saved" : "Saved earlier edits. Newer edits are unsaved."
                } else {
                    status = dirty ? "Copy saved. Original has unsaved edits." : "Copy saved"
                }
            } catch {
                if !ready {
                    // A save can settle after WebKit terminates. Keep the
                    // recovery explanation instead of claiming edits are open.
                    if wrote {
                        problem = "The file was saved, but the editor closed before confirming its revision. Reopen the file to verify your work. Recovery copies have been kept."
                    }
                    return
                }
                if !copy, !wrote, ![.changed, .readOnly, .invalid].contains(error as? DocumentFileError) {
                    // Save the candidate digest only for a write that may have started.
                    uncertain = attemptedWrite ?? uncertain
                }
                status = dirty ? "Unsaved edits" : ""
                problem = wrote ? "File saved. The editor could not confirm its current revision." :
                    ((error as? DocumentFileError)?.errorDescription ?? "Save could not be confirmed. Your edits are still open.")
            }
            attemptedWrite = nil
        }
    }

    private var attemptedWrite: Data?

    private func receive(_ type: String, _ message: [String: Any]) {
        switch type {
        case "ready":
            busy = false
            ready = true
            status = "On this device"
        case "reviewDraft":
            reviewDraftPresent = message["present"] as? Bool == true
        case "reviewerName":
            chooseReviewerName()
        case "dirty":
            isDirty(message["dirty"] as? Bool == true || recoveredNeedsSave)
            if !dirty { clearCheckpoint() }
            if dirty, !busy { status = "Unsaved edits" }
            if dirty, recoveryEnabled, recoveryStore == nil {
                recoveryWarning = "Recovery is unavailable. Save your edits to a Word file."
            }
        case "imageError":
            imageProblem = "Could not insert the image. Choose a readable PNG or JPEG up to 40 MB."
        case "imageImporting":
            imageProblem = nil
        case "error":
            if !saving { busy = false }
            problem = message["message"] as? String ?? "The editor could not complete the operation."
        case "terminated":
            if !saving { busy = false }
            let hadUnsavedEdits = dirty
            let hadUnpostedReply = reviewDraftPresent
            ready = false
            editor.onMessage = nil
            // Drafts live in WebKit memory. A terminated process cannot post or
            // discard them, so do not gate native recovery on the dead bridge.
            reviewDraftPresent = false
            // Detach the completed checkpoint from this dead working session.
            // Opening another file must not delete the only recoverable edits.
            recoveryID = UUID()
            checkpointVersion = nil
            recoveryWarning = nil
            canRecover = recoveryStore != nil
            let explanation = hadUnsavedEdits ? "The editor closed unexpectedly. Check Recover Edits for a recovery copy. Edits after its checkpoint may be missing." :
                "The editor closed unexpectedly. Reopen the file to continue."
            problem = explanation + (hadUnpostedReply ? " Unposted reply text could not be recovered." : "")
            if let source {
                lastOpen = { [weak self] in self?.open(source) }
                canRetryOpen = true
            }
            isDirty(false)
        default: break
        }
    }

    private func checkpoint() async {
        guard recoveryEnabled, ready, dirty, !busy, let recoveryStore else { return }
        guard let key = availableRecoveryKey(recoveryStore) else { return }
        let id = recoveryID
        let host = editor
        let displayName = name
        do {
            // Dirty is a state transition, not an edit counter. Later replies and
            // changes must refresh recovery even while the document stays dirty.
            let currentVersion = try await host.version()
            guard currentVersion != checkpointVersion else { return }
            let snapshot = try await host.snapshot()
            guard id == recoveryID, editor === host, ready, dirty, recoveryEnabled else { return }
            // The cached key is loaded off the UI thread. The final replacement
            // stays synchronous so discard/switch cannot race a late checkpoint.
            try recoveryStore.save(RecoveryDocument(id: id, name: displayName,
                bytes: snapshot.bytes, revision: snapshot.version, date: Date()), using: key)
            checkpointVersion = snapshot.version
            recoveryWarning = nil
        } catch {
            guard id == recoveryID, editor === host, ready, dirty, recoveryEnabled else { return }
            recoveryWarning = (error as? RecoveryError)?.errorDescription ?? "Recovery is unavailable. Save your edits to a Word file."
        }
    }

    private func availableRecoveryKey(_ store: RecoveryStore) -> SymmetricKey? {
        if let recoveryKey { return recoveryKey }
        if keyLoadStarted == nil, Date() >= keyRetryAfter {
            keyLoadStarted = Date()
            Task { [weak self] in
                do {
                    let key = try await Task.detached(priority: .utility) { try store.loadKey() }.value
                    self?.recoveryKey = key
                    self?.keyFailure = nil
                } catch {
                    self?.keyFailure = (error as? RecoveryError)?.errorDescription ?? "Recovery is unavailable. Save your edits to a Word file."
                    self?.keyRetryAfter = Date().addingTimeInterval(10)
                }
                self?.keyLoadStarted = nil
            }
        }
        if let keyFailure { recoveryWarning = keyFailure }
        else if let started = keyLoadStarted, Date().timeIntervalSince(started) >= 5 {
            recoveryWarning = "Recovery is delayed. Save your edits to a Word file."
        }
        return nil
    }

    private func clearCheckpoint() {
        do {
            try recoveryStore?.remove(recoveryID)
            recoveryWarning = nil
            checkpointVersion = nil
        } catch { recoveryWarning = "Could not remove the recovery copy. Try again from the app menu." }
    }

    @objc func showRecovery() { offerRecovery() }

    private func offerRecovery(automatic: Bool = false) {
        guard !busy, let store = recoveryStore else { return }
        let lookup = UUID()
        recoveryLookupID = lookup
        Task { [weak self] in
            do {
                let documents = try await Task.detached(priority: .userInitiated) { try store.documents() }.value
                guard let self, self.recoveryLookupID == lookup, !self.busy else { return }
                self.recoveryLookupID = nil
                self.presentRecovery(documents, automatic: automatic)
            } catch {
                guard let self, self.recoveryLookupID == lookup else { return }
                self.recoveryLookupID = nil
                self.problem = "Recovery copies could not be opened. Check that your login Keychain is unlocked."
            }
        }
    }

    private func presentRecovery(_ documents: [RecoveryDocument], automatic: Bool) {
        guard !documents.isEmpty else {
            if automatic { return }
            let alert = NSAlert()
            alert.messageText = "No recovery copies available"
            alert.runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Unsaved edits found"
        alert.informativeText = "Open a copy to review your edits, then choose Save a Copy to keep it as a Word file. Your most recent edits may be missing."
        let choices = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 360, height: 26))
        choices.setAccessibilityLabel("Recovery copy")
        choices.addItems(withTitles: documents.map { $0.name + " · " + $0.date.formatted() })
        alert.accessoryView = choices
        alert.addButton(withTitle: "Open Copy")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let document = documents[choices.indexOfSelectedItem]
        confirmLeaving({ [weak self] in
            self?.loadCandidate(URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(URL(fileURLWithPath: document.name).lastPathComponent),
                sample: true, recovered: document)
        }, clearDirty: false)
    }

    @objc private func toggleRecovery(_ item: NSMenuItem) {
        UserDefaults.standard.set(recoveryEnabled, forKey: "recoveryDisabled")
        item.state = recoveryEnabled ? .on : .off
        recoveryWarning = nil
        checkpointVersion = nil
    }

    @objc private func deleteRecovery() {
        let alert = NSAlert()
        alert.messageText = "Delete recovery copies?"
        alert.informativeText = "Saved Word files are kept. Recovery stays off until you enable it again."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Delete Recovery Copies")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        recoveryLookupID = nil
        do {
            try recoveryStore?.removeAll()
            UserDefaults.standard.set(true, forKey: "recoveryDisabled")
            recoveryWarning = nil
            installMenu()
        } catch { problem = "Recovery copies could not be deleted. Try again." }
    }

    private func announce(_ message: String) {
        guard let window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private func isDirty(_ value: Bool) {
        dirty = value
        window?.isDocumentEdited = value
    }

    private func installMenu() {
        let app = NSApplication.shared
        let root = NSMenu()
        for menu in [NSMenu(title: "SuperDoc Local"), NSMenu(title: "File"), NSMenu(title: "Edit"), NSMenu(title: "View")] {
            let item = NSMenuItem()
            root.addItem(item)
            item.submenu = menu
        }
        let appMenu = root.items[0].submenu!
        appMenu.addItem(withTitle: "About SuperDoc Local", action: #selector(showAbout), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Reviewer Name…", action: #selector(chooseReviewerName), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(UpdateController.check), keyEquivalent: "").target = updates
        let automatic = appMenu.addItem(withTitle: "Check for Updates Automatically", action: #selector(UpdateController.toggleAutomatic(_:)), keyEquivalent: "")
        automatic.target = updates
        automatic.state = updates?.automaticallyChecks == true ? .on : .off
        appMenu.addItem(withTitle: "Install Downloaded Update…", action: #selector(UpdateController.installPending), keyEquivalent: "").target = updates
        appMenu.addItem(withTitle: "Encrypted Recovery", action: #selector(toggleRecovery(_:)), keyEquivalent: "").target = self
        appMenu.items.last?.state = recoveryEnabled ? .on : .off
        appMenu.addItem(withTitle: "Delete Recovery Copies…", action: #selector(deleteRecovery), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit SuperDoc Local", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = root.items[1].submenu!
        file.addItem(withTitle: "Recover Edits…", action: #selector(showRecovery), keyEquivalent: "").target = self
        for (title, action, key) in [
            ("Open…", #selector(chooseFile), "o"),
            ("Open Review Example", #selector(openSample), ""),
        ] {
            file.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        let saveItem = file.addItem(withTitle: saveTitle, action: #selector(save), keyEquivalent: "s")
        saveItem.target = self
        saveMenuItem = saveItem
        let copyItem = file.addItem(withTitle: "Save a Copy…", action: #selector(saveCopy), keyEquivalent: "S")
        copyItem.target = self
        copyMenuItem = copyItem
        updateSaveMenu()
        file.addItem(.separator())
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = root.items[2].submenu!
        for (title, selector, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"),
                                      ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        let view = root.items[3].submenu!
        let reviewItem = view.addItem(withTitle: "Toggle Review", action: #selector(toggleReview), keyEquivalent: "r")
        reviewItem.keyEquivalentModifierMask = [.command, .control]
        reviewItem.target = self
        view.addItem(.separator())
        let appearanceItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        let appearance = NSMenu(title: "Appearance")
        for choice in LocalAppearance.allCases {
            let item = appearance.addItem(withTitle: choice.title, action: #selector(setAppearance(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = choice.rawValue
            item.state = choice == self.appearance ? .on : .off
        }
        appearanceItem.submenu = appearance
        view.addItem(appearanceItem)
        let accentItem = NSMenuItem(title: "Accent", action: nil, keyEquivalent: "")
        let accentMenu = NSMenu(title: "Accent")
        for choice in LocalAccent.allCases {
            let item = accentMenu.addItem(withTitle: choice.title, action: #selector(setAccent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = choice.rawValue
            item.state = choice == accent ? .on : .off
        }
        accentItem.submenu = accentMenu
        view.addItem(accentItem)
        app.mainMenu = root
    }

    private func updateSaveMenu() {
        saveMenuItem?.title = saveTitle
        copyMenuItem?.isHidden = ready && !canSaveCopySeparately
    }

    @objc private func showAbout() {
        if let aboutWindow {
            aboutWindow.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: AboutView(info: aboutInfo)))
        window.title = "About SuperDoc Local"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        aboutWindow = window
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleReview() {
        guard ready, !busy else { return }
        Task {
            do { try await editor.toggleReview() }
            catch { problem = "Review could not be opened. Try the Review button in the document toolbar." }
        }
    }

    @objc private func setAppearance(_ item: NSMenuItem) {
        guard let value = item.representedObject as? String, let choice = LocalAppearance(rawValue: value) else { return }
        appearance = choice
        NSApp.appearance = choice.native
        UserDefaults.standard.set(value, forKey: "editorAppearance")
        item.menu?.items.forEach { $0.state = $0 === item ? .on : .off }
        applyEditorAppearance()
    }

    @objc private func setAccent(_ item: NSMenuItem) {
        guard let value = item.representedObject as? String, let choice = LocalAccent(rawValue: value) else { return }
        accent = choice
        UserDefaults.standard.set(value, forKey: "editorAccent")
        item.menu?.items.forEach { $0.state = $0 === item ? .on : .off }
        applyEditorAppearance()
    }

    // The editor waits for an answer before it posts a first comment or starts
    // suggesting, so every path here ends by sending it the current name.
    @objc private func chooseReviewerName() {
        guard saveReviewerName == nil else { return }
        guard let window, window.attachedSheet == nil else {
            applyReviewerName()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Your reviewer name"
        alert.informativeText = "This name is saved in the Word file with the comments and tracked changes you add. Ones you already added keep their name."
        let field = NSTextField(string: reviewerName.isEmpty ? NSFullUserName() : reviewerName)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        field.placeholderString = "Name"
        field.setAccessibilityLabel("Reviewer name")
        field.delegate = self
        alert.accessoryView = field
        let save = alert.addButton(withTitle: "Save Name")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = field
        save.isEnabled = !Self.cleaned(field.stringValue).isEmpty
        saveReviewerName = save
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            self.saveReviewerName = nil
            let name = Self.cleaned(field.stringValue)
            if response == .alertFirstButtonReturn, !name.isEmpty {
                self.reviewerName = name
                UserDefaults.standard.set(name, forKey: "reviewerName")
            }
            self.applyReviewerName()
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        saveReviewerName?.isEnabled = !Self.cleaned(field.stringValue).isEmpty
    }

    // The name becomes an XML attribute in the Word file. A pasted control
    // character would make that file unreadable.
    private static func cleaned(_ name: String) -> String {
        let scalars = name.unicodeScalars.map { scalar -> Unicode.Scalar in
            scalar.properties.generalCategory == .control || scalar.properties.isNoncharacterCodePoint ? " " : scalar
        }
        return String(String.UnicodeScalarView(scalars)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func applyReviewerName() {
        editor.applyReviewer(reviewerName)
        pendingEditor?.applyReviewer(reviewerName)
    }

    private func applyEditorAppearance() {
        editor.applyAppearance(appearance.rawValue, accent: accent.rawValue)
        pendingEditor?.applyAppearance(appearance.rawValue, accent: accent.rawValue)
    }
}
