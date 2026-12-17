import AppKit
import SwiftUI
import WebKit

struct WebSurface: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct WorkspaceView: View {
    @ObservedObject var workspace: Workspace
    private enum WelcomeAction: Hashable { case open, sample }
    @FocusState private var welcomeAction: WelcomeAction?
    @Environment(\.colorScheme) private var scheme

    private var accent: Color {
        scheme == .dark ? Color(red: 0.27, green: 0.48, blue: 0.38) : Color(red: 0.21, green: 0.38, blue: 0.30)
    }

    var body: some View {
        VStack(spacing: 0) {
            if workspace.ready {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(workspace.opening ? "Opening document…" : workspace.status,
                              systemImage: workspace.dirty ? "circle.dotted" : "checkmark.circle")
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                            .help(workspace.status)
                        if workspace.reviewDraftPresent {
                            Text("Unposted reply. Return to Review to post and save it.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        if !workspace.recoveryStatus.isEmpty {
                            Text(workspace.recoveryStatus).font(.caption2).lineLimit(1)
                                .help(workspace.recoveryStatus)
                                .accessibilityLabel(workspace.recoveryStatus)
                        }
                    }
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
                    Spacer()
                    Button("Open…", action: workspace.chooseFile)
                    Button("Save a Copy…", action: workspace.saveCopy)
                    Button("Save", action: workspace.save).buttonStyle(.borderedProminent).tint(accent)
                }
                .font(.callout)
                .padding(.horizontal, 18).padding(.vertical, 9)
                .disabled(workspace.busy)
                Divider()
            }
            if let message = workspace.problem {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(.orange).accessibilityHidden(true)
                    Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.updatesFrequently)
                    Spacer()
                    if workspace.canRecover { Button("Recover Edits…", action: workspace.showRecovery) }
                    if workspace.canRetryOpen { Button("Retry", action: workspace.retryOpen) }
                    if workspace.ready { Button("Save a Copy…", action: workspace.saveCopy) }
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(Color.orange.opacity(0.10))
            }
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                if workspace.ready {
                    WebSurface(webView: workspace.editor.view).id(ObjectIdentifier(workspace.editor))
                        .allowsHitTesting(!workspace.opening)
                }
                if let candidate = workspace.pendingEditor {
                    WebSurface(webView: candidate.view).id(ObjectIdentifier(candidate))
                        .opacity(0).allowsHitTesting(false).accessibilityHidden(true)
                }
                if workspace.opening && !workspace.ready {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Opening document…").font(.headline)
                    }.accessibilityElement(children: .combine)
                } else if !workspace.ready {
                    welcome
                }
            }
        }
        .dropDestination(for: URL.self) { files, _ in
            guard let file = files.first, file.isFileURL, !workspace.busy else { return false }
            workspace.open(file)
            return true
        }
    }

    private var welcome: some View {
        VStack(alignment: .center, spacing: 16) {
            if let iconURL = Bundle.main.url(forResource: "Local", withExtension: "icns"),
               let icon = NSImage(contentsOf: iconURL) {
                Image(nsImage: icon).resizable().interpolation(.high).frame(width: 84, height: 84)
                    .accessibilityHidden(true)
            }
            Text("SuperDoc Local").font(.system(size: 38, weight: .semibold, design: .serif))
                .accessibilityAddTraits(.isHeader)
            Text("Edit and review Word files from your Mac or Proton Drive, even offline.")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            VStack(spacing: 10) {
                Button("Open Word Document", action: workspace.chooseFile)
                    .buttonStyle(.borderedProminent).tint(accent)
                    .controlSize(.large)
                    .focusable().focused($welcomeAction, equals: .open)
                Button("Try the Review Example", action: workspace.openSample)
                    .buttonStyle(.link).controlSize(.large)
                    .focusable().focused($welcomeAction, equals: .sample)

            }.padding(.top, 8)
        }
        .onAppear { welcomeAction = .open }
        .onKeyPress(.return) {
            if welcomeAction == .sample { workspace.openSample() }
            else { workspace.chooseFile() }
            return .handled
        }
        .onKeyPress(.tab) {
            welcomeAction = welcomeAction == .open ? .sample : .open
            return .handled
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RadialGradient(colors: [accent.opacity(0.12), .clear], center: .center, startRadius: 28, endRadius: 340)
                .accessibilityHidden(true)
        }
    }
}
