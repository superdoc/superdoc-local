import AppKit
import SwiftUI

struct AboutInfo {
    private struct EditorVersions: Decodable {
        let editorSDK: String
        let docxEngine: String
    }

    let appVersion: String
    let editorSDK: String
    let docxEngine: String
    let lastUpdate: Date

    init(bundle: Bundle = .main, defaults: UserDefaults = .standard, now: Date = .now) {
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "Unknown"
        appVersion = "\(version) (\(build))"

        let versions = bundle.url(forResource: "editor-versions", withExtension: "json").flatMap { url in
            try? JSONDecoder().decode(EditorVersions.self, from: Data(contentsOf: url))
        }
        editorSDK = versions?.editorSDK ?? "Unavailable"
        docxEngine = versions?.docxEngine ?? "Unavailable"

        let receiptKey = "openedAppBuild"
        let receipt = defaults.dictionary(forKey: receiptKey)
        if receipt?["version"] as? String == appVersion, let opened = receipt?["opened"] as? Date {
            lastUpdate = opened
        } else {
            lastUpdate = now
            defaults.set(["version": appVersion, "opened": now], forKey: receiptKey)
        }
    }
}

struct AboutView: View {
    let info: AboutInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().interpolation(.high).frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                Text("SuperDoc Local")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                detail("App version", info.appVersion)
                detail("SuperDoc editor SDK", info.editorSDK)
                detail("DOCX Engine", info.docxEngine)
                detail("Last update", info.lastUpdate.formatted(date: .abbreviated, time: .shortened))
                    .help("First launch of this version on this Mac.")
                    .accessibilityHint("First launch of this version on this Mac.")
            }
            .textSelection(.enabled)
            Divider()
            HStack(spacing: 16) {
                Link("SuperDoc on GitHub", destination: URL(string: "https://github.com/superdoc/docx-editor")!)
                Link("SuperDoc Local on GitHub", destination: URL(string: "https://github.com/superdoc/superdoc-local")!)
            }
        }
        .padding(22)
        .frame(width: 374, alignment: .leading)
    }

    private func detail(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }
}
