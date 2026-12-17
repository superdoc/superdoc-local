import AppKit
import Sparkle

@MainActor
final class UpdateController: NSObject, SPUUpdaterDelegate, NSMenuItemValidation {
    private var controller: SPUStandardUpdaterController?
    var prepareInstallation: ((@escaping () -> Void) -> Void)?
    private var pendingInstall: (() -> Void)?

    override init() {
        super.init()
        guard let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              URL(string: feed)?.scheme == "https",
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              Data(base64Encoded: key)?.count == 32 else { return }
        controller = SPUStandardUpdaterController(startingUpdater: false,
            updaterDelegate: self, userDriverDelegate: nil)
        controller?.updater.sendsSystemProfile = false
        controller?.updater.automaticallyDownloadsUpdates = false
        controller?.startUpdater()
    }

    @objc func check() {
        guard let controller else {
            let alert = NSAlert()
            alert.messageText = "Updates are not configured in this preview"
            alert.informativeText = "The release build needs a signed update feed. You can continue editing offline."
            alert.runModal()
            return
        }
        controller.checkForUpdates(nil)
    }

    @objc func toggleAutomatic(_ item: NSMenuItem) {
        guard let updater = controller?.updater else { check(); return }
        updater.automaticallyChecksForUpdates.toggle()
        item.state = updater.automaticallyChecksForUpdates ? .on : .off
    }

    var automaticallyChecks: Bool { controller?.updater.automaticallyChecksForUpdates ?? false }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(installPending) { return pendingInstall != nil }
        if item.action == #selector(toggleAutomatic(_:)) {
            item.state = automaticallyChecks ? .on : .off
            return controller != nil
        }
        if item.action == #selector(check) { return controller?.updater.canCheckForUpdates ?? true }
        return true
    }

    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        pendingInstall = installHandler
        installPending()
        return true
    }

    @objc func installPending() {
        guard let pendingInstall else { return }
        prepareInstallation? { [weak self] in
            self?.pendingInstall = nil
            pendingInstall()
        }
    }
}
