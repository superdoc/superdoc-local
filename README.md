# SuperDoc Local

Open, review, and save Word documents on your Mac. Use a file selected in Finder, including a downloaded DOCX in Proton Drive or Google Drive, or choose **Try the Review Example** for a synthetic document with comments and tracked changes.

## Download the Mac preview

[Download SuperDoc Local for Mac](https://github.com/superdoc/superdoc-local/releases/download/v0.2.5/SuperDoc-Local-mac.zip). Unzip the download and move **SuperDoc Local** into Applications. The app is signed and notarized and requires macOS 15 or newer. Start with the review example or a copy of your file. [Release notes and checksums](https://github.com/superdoc/superdoc-local/releases/tag/v0.2.5).

## Build and run

Install Node 24, Xcode with its command-line tools, and Python 3 for fixture generation and verification. From this repository:

```sh
git clone https://github.com/superdoc/superdoc-local.git
cd superdoc-local
./scripts/bootstrap.sh
```

Use `./scripts/bootstrap.sh --build-only` to build without launching. The script checks prerequisites and installs the locked dependencies. The first build needs internet access. Afterward, open `build/macos/SuperDoc Local.app` to edit offline. macOS 15 or newer is required.


The output is a universal, sandboxed Mac app with a local ad hoc signature. Internet access is used to install the pinned dependencies. Editing uses the bundled editor and does not require a SuperDoc account.

This is a **Mac developer preview**. The downloadable app is signed and notarized; the bootstrap output uses an ad hoc development signature. Continuous spoken VoiceOver, a fresh macOS user account, physical second-device Proton behavior and Intel runtime qualification remain unverified. See the release record for the scope of the completed checks.

The Appearance menu offers System, Light and Dark with Warm Neutral or Pine. The choice is local to the Mac and does not change the document. Review uses a continuous vertical list with no pagination. Native checks cover small and dense lists, keyboard navigation, distant passage selection and retained reply drafts. See the [verification record](docs/release.md) for completed checks and remaining distribution limits.

## Try the review workflow

1. Open the review example and use **Save Example…** to choose where to save it. Use **⌘S** to update that file afterward. You can also open a DOCX from Finder with **Open With**.
2. Reply to the comment about the south path. Accept the proposed start time, reject the proposed closing time, and leave the change to the number of maps pending.
3. Press **⌘S**, close the document window, and open the saved DOCX in Word.

If the original changes outside the app, use **Save a Copy** to preserve your edits. If a file is online-only, make it available locally before opening it offline. **Saved** confirms the file write. The storage provider reports sync separately.

## Verify a change

```sh
npm test
bash scripts/test-webkit.sh
npm run test:corpus
npm run test:stress
```

For the encrypted recovery store, also run:

```sh
swiftc -swift-version 6 Apple/RecoveryStore.swift Test/RecoveryProof.swift -o build/recovery-proof && build/recovery-proof
```

This test uses an isolated temporary directory and a temporary Keychain item, then removes both. The native app additionally supports crash recovery and Sparkle updates. The build fetches pinned Sparkle 2.11.0 from its official GitHub release and verifies its archive SHA-256. An ad hoc development build disables library validation to load the ad hoc framework. Developer ID release builds retain library validation.

The corpus covers lists, footers, merged cells, images, page breaks and a later-page comment thread. WebKit checks exercise the actual custom review controls, draft retention, continuous list scrolling with bounded rendering, save/export/reopen, comment-only dirty state and blocked network requests. The stress fixture adds 10,000 synthetic revision marks, long author names and 60 more threads. Run native WebKit checks sequentially because they use foreground windows.

The default WebKit command also checks the native workspace after an editor termination. It uses an isolated temporary recovery directory and Keychain service. Posted replies stay in the completed recovery copy, unposted drafts are identified as lost, and opening another file retains the unrecovered copy.

## Build on it

- `Editor/review.js`: custom review panel, threads, navigation and decisions.
- `Editor/editor.js` and `Editor/editor.css`: editor lifecycle, narrow native bridge and visual design.
- `Apple/`: SwiftUI shell, security-scoped files, coordinated saves, encrypted recovery and updater.
- `scripts/`: reproducible builds, synthetic fixtures and verification.

Keep file permissions and storage in the native host. A new file provider should integrate at that boundary, preserving baseline checks and confirmed readback. See [contributing](CONTRIBUTING.md) and [agent instructions](AGENTS.md).

- [Architecture and file boundary](docs/architecture.md)
- [Using the Mac app](docs/first-use.md)
- [Privacy](docs/privacy.md)
- [Verification and release](docs/release.md)
- [UX and document qualification](docs/ux-qualification.md)
- [SuperDoc load and save](https://docs.superdoc.dev/editor/load-and-save-documents/)
- [SuperDoc DOCX support](https://docs.superdoc.dev/editor/docx-support/)

## License

Application source: **AGPL-3.0-only**, see [LICENSE](LICENSE). SuperDoc and other dependencies retain their own licenses. The DOCX Engine is separately licensed proprietary software; this repository does not relicense it. Read [third-party notices](THIRD_PARTY_NOTICES.md) before installing or distributing.
