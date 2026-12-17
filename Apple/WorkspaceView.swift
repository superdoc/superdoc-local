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

    private var palette: LocalPalette { LocalPalette(scheme, workspace.accent) }
    private static let mark: NSImage? = Bundle.main.url(forResource: "SuperDocMark", withExtension: "webp").flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        VStack(spacing: 0) {
            if workspace.ready { fileHeader }
            if let message = workspace.problem ?? workspace.imageProblem {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(palette.warningInk).accessibilityHidden(true)
                    Text(message).font(.callout).foregroundStyle(palette.warningInk).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.updatesFrequently)
                    Spacer()
                    if workspace.canRecover { Button("Recover Edits…", action: workspace.showRecovery) }
                    if workspace.canRetryOpen { Button("Retry", action: workspace.retryOpen) }
                    if workspace.problem == nil {
                        Button("Dismiss") { workspace.imageProblem = nil }
                    } else if workspace.ready {
                        if workspace.canSaveCopySeparately {
                            primaryButton("Save a Copy…", action: workspace.saveCopy)
                        } else {
                            primaryButton(workspace.saveTitle, action: workspace.save)
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .padding(.top, workspace.ready ? 0 : 30)
                .background(palette.warning)
            }
            ZStack {
                palette.chrome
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
        .ignoresSafeArea(.container, edges: .top)
        .dropDestination(for: URL.self) { files, _ in
            guard let file = files.first, file.isFileURL, !workspace.busy else { return false }
            workspace.open(file)
            return true
        }
    }

    private var fileHeader: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                HStack(spacing: 10) {
                    if let mark = Self.mark {
                        Image(nsImage: mark).resizable().interpolation(.high).scaledToFit()
                            .frame(width: 17, height: 19)
                            .clipShape(.rect(cornerRadius: 4)).accessibilityHidden(true)
                    }
                    Text(workspace.isReviewExample ? "Review example" : workspace.name)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1).truncationMode(.middle)
                        .help(workspace.name)
                    HStack(spacing: 5) {
                        Image(systemName: workspace.dirty ? "circle.fill" : "checkmark.circle")
                            .font(.system(size: workspace.dirty ? 5 : 11))
                            .accessibilityHidden(true)
                        Text(workspace.opening ? "Opening document…" : workspace.status)
                            .font(.caption).lineLimit(1).help(workspace.status)
                    }
                    .foregroundStyle(palette.muted)
                    .accessibilityAddTraits(.updatesFrequently)
                    .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 6)
                    if geometry.size.width < 760 {
                        Menu {
                            Button("Open…", action: workspace.chooseFile)
                            if workspace.canSaveCopySeparately {
                                Button("Save a Copy…", action: workspace.saveCopy)
                            }
                        } label: {
                            Label("File actions", systemImage: "ellipsis")
                        }
                        .labelStyle(.iconOnly)
                        .fixedSize()
                    } else {
                        Button("Open…", action: workspace.chooseFile)
                        if workspace.canSaveCopySeparately {
                            Button("Save a Copy…", action: workspace.saveCopy)
                        }
                    }
                    primaryButton(workspace.saveTitle, action: workspace.save)
                }
                .buttonStyle(.borderless)
                .font(.callout.weight(.medium))
                .foregroundStyle(palette.ink)
                .padding(.leading, 82).padding(.trailing, 18)
                .frame(height: 49)
                .disabled(workspace.busy)
            }
            .frame(height: 49)
            if workspace.reviewDraftPresent || (workspace.dirty && workspace.recoveryWarning != nil) {
                HStack(spacing: 13) {
                    if workspace.reviewDraftPresent {
                        Text("Unposted reply").help("Return to Review to post and save your reply.")
                            .accessibilityLabel("Unposted reply. Return to Review to post and save it.")
                    }
                    if workspace.dirty, let warning = workspace.recoveryWarning {
                        Text(warning).lineLimit(1).help(warning)
                    }
                    Spacer()
                }
                .font(.caption2)
                .foregroundStyle(palette.muted)
                .padding(.leading, 83).padding(.trailing, 18).padding(.bottom, 6)
            }
            Rectangle().fill(palette.line).frame(height: 1).accessibilityHidden(true)
        }
        .background(palette.chrome)
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.borderedProminent)
            .tint(palette.primary)
            .foregroundStyle(palette.onPrimary)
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
            Text("Edit and review Word files from Finder, even offline.")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            VStack(spacing: 10) {
                Button(action: workspace.chooseFile) {
                    Text("Open Word Document")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(palette.onPrimary)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 36)
                        .background(palette.primary, in: .rect(cornerRadius: 8))
                        .overlay {
                            if welcomeAction == .open {
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(palette.primary, lineWidth: 2)
                                    .padding(-4)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                .buttonStyle(.plain)
                .focusable().focused($welcomeAction, equals: .open)
                Button("Try the Review Example", action: workspace.openSample)
                    .buttonStyle(.link).controlSize(.large)
                    .focusable().focused($welcomeAction, equals: .sample)
                    .tint(palette.primary)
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
            RadialGradient(colors: [palette.primary.opacity(scheme == .dark ? 0.06 : 0.09), .clear], center: .center, startRadius: 28, endRadius: 340)
                .accessibilityHidden(true)
        }
    }
}
