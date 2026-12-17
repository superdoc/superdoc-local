# SuperDoc Local

This is a macOS 15+ SwiftUI/WebKit DOCX editor. Read README.md first.

- Build: `./scripts/bootstrap.sh --build-only` (Node 24+, Xcode, Python 3).
- Tests: `npm test`, `bash scripts/test-webkit.sh`, `npm run test:corpus`, `npm run test:stress`.
- The WebKit proofs open foreground native test windows. Do not run them concurrently.
- Run native rendering checks on an unlocked Mac with the proof window visible. A hidden/locked session can suspend WebKit rendering; record that as a test hold, not an application regression or a pass.
- The SuperDoc pin is shared by the manifest and lockfile. Use the v2 public controllers and verify installed types before changing integration code. The stable update workflow merges a pin only after native checks pass. Signing and publishing remain separate release steps.
- Review is application-owned. Keep `ui.comments: false`; never switch to built-in bubbles or inspect rendered document marks to determine document identity.
- Review is one continuous vertical list, with no pagination or More controls. Use the pinned TanStack Virtual Core adapter to bound mounted rows, preserve focused/selected items, and support keyboard access across the whole list. Verify small and dense inputs, distant selection, variable row heights and drafts during scrolling.
- Preserve `{ id, story }` targets, mutation receipts, serialized saves, revision checks, readback and comment-only dirty tracking.
- WebKit termination must clear unavailable in-memory drafts and detach its completed recovery checkpoint. Opening another document must retain that unrecovered copy. The default WebKit suite also exercises the real native workspace with isolated recovery storage.
- Keep replies in native DOCX threads. Unposted drafts stay in memory and must be confirmed before leaving.
- Configured Mac builds check the HTTPS update feed by default. Preserve the user's saved Sparkle preference and require confirmation before installation. Signing and publishing still use the release feed workflow.
- Cancelling update installation must return to the document window. Return to Review raises that window and focuses the retained reply draft, even when the updater window was in front. Keep the second-window regression in the native workspace proof.
- Keep appearance tokens in Editor/palettes.json. Update the live WebView without rebuilding the editor. Exercise retained zoom, scroll and drafts when changing themes, and route SDK context-menu comments to the existing custom panel.
- No accounts, document telemetry, remote document assets or collaboration backend. Use Finder locations for Proton and Google Drive; the provider owns sync. Confirm local save and provider readback independently.
- Use only synthetic fixtures in source. Keep private documents, recordings, credentials and internal release history out of Git.
- App source is AGPL-3.0-only. Dependencies retain their own terms, including the separately licensed DOCX Engine. See THIRD_PARTY_NOTICES.md.
- Read docs/architecture.md, docs/privacy.md and docs/ux-qualification.md before changing file, recovery or review behavior.
- Do not label an ad hoc build signed for distribution, notarized, or production ready. Record test versions and remaining gaps.
- Preserve each notarization submission independently of build/macos. Resume its saved submission instead of uploading it again, verify Apple's archive digest, and package a fresh extraction of the accepted archive.
- Unavailable provider files must leave the current editor and unsaved work intact, with useful Finder/download guidance rather than a raw provider error code.
