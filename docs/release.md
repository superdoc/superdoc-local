# Source preview verification and release

This is a Mac developer preview, built from pinned SuperDoc 2.41.0 and Sparkle 2.11.0. The source builds a universal arm64/x86_64 app targeting macOS 15+. Runtime checks below used Apple M4 Max, arm64 and macOS 26.6.2. Compiling an Intel slice does not establish Intel runtime qualification.

## Reproduce the checks

```sh
./scripts/bootstrap.sh --build-only
npm test
bash scripts/test-webkit.sh
npm run test:corpus
npm run test:stress
```

Run foreground WebKit checks sequentially. Test outputs and native-resolution captures stay under ignored `build/`. The corpus records source commit and input/output hashes. Do not upload private documents, filenames, captures or logs in issues.

## Verified behaviors

- File tests exercise coordinated replacement, readback, competing changes, uncertain outcomes, read-only/deleted sources and copy protection.
- Encrypted recovery tests exercise restart, ciphertext privacy, replacement, tamper rejection, missing keys and deletion.
- Real Mac WebKit tests drive custom-panel reply, Accept and Reject, save/export/readback/reopen, and independent OOXML checks for the expected review state, table, header and image.
- Panel checks cover four window/zoom combinations, retained drafts, stable composer focus, action containment, no floating bubbles, captured-selection comments and resolve/reopen.
- Explicitly injected failure receipts check reply text retention, duplicate-submit protection and isolation of obsolete asynchronous results. These are integration fault tests, not evidence of an engine failure.
- The generated dense input contains 10,000 additional body revision marks, long author names, 60 additional threads and header/footer revisions. Its queue mounts at most 50 rows. A story-qualified header decision is checked independently against unchanged body/footer revisions, including the reused source Word ID.
- CSP verification rejects a deliberate outbound request. Runtime assets are bundled, and editor telemetry is disabled.

The independent checks assert known synthetic content. They do not prove compatibility with every DOCX or every Word feature. An earlier corpus attempt encountered a render-readiness timeout; a targeted retry passed. Keep that bounded failure visible when assessing preview reliability rather than presenting repeatability as universal.

The complete four-fixture corpus passed on the subsequent run. The strengthened dense fixture surfaced 5,005 logical revisions and 61 comment records and passed the independent header/body/footer check. The continuous-list result below supersedes earlier pagination measurements.

## Before distributing a production binary

Require Developer ID signing, hardened runtime, successful notarization/stapling and Gatekeeper verification on a fresh user account. Keep the existing bundle identifier. The included notarization script requires the verified release team and profile; there are no signing credentials in source.

Qualify continuous VoiceOver spoken interaction, fresh-user and unaided first use independently before a production release. These remain unverified in this Mac developer preview. Signed updater upgrade/failure checks are described below. Desktop client/web sync checks have a narrower scope than physical second-device qualification; do not describe them as phone proof. Each phone editor requires its own physical-device qualification. The [signed and notarized 0.2.9 Mac preview](https://github.com/superdoc/superdoc-local/releases/tag/v0.2.9) enables periodic checks by default and honors any saved setting. Installation requires confirmation. Review the [update feed and checks](../updates/README.md) before distributing it.

Repeat the Word desktop review/resave/reopen checks on the release candidate. Record Word/macOS versions and exact input/output hashes. A successful app reopen alone is not Word desktop verification.

For Proton and Google Drive, use locally available synthetic DOCX files and the native Finder picker. Confirm the same-file save and review round trip, then compare a web download with the saved file and check version history on the original entry. Verify an online-only open and a synced competing edit with Save a Copy recovery. For Proton, track the physical second-device offline and competing-edit checks separately from the Mac preview. The local app's Saved status confirms a file write.

## Signed packaging

```sh
SUPERDOC_LOCAL_SIGN_IDENTITY='Developer ID Application: your verified identity' npm run mac
```

Use `scripts/notarize-mac.sh` with the documented environment variables in that script. Review dependency distribution terms and preserve bundled notices. Do not pass credentials in shell history or commit them.

## Word desktop return check

The synthetic merged-table export was opened and resaved in Microsoft 365 Word 2611, build 16.0.20625.20232 (64-bit). Visual inspection confirmed the accepted 9:00 a.m. start, original noon closing, pending two/five replacement, native reply, header, image, footer and merged table with distinct East/West cells. The Word-resaved file passed independent OOXML preservation checks and reopened in the Mac WebKit proof with both comment entries and the remaining logical revision.

A separate bounded Word UI session completed Save As, close and reopen. Inspected reopened-document and native-comment screenshots confirmed the same review state. The returned saved file passed independent OOXML checks, including original embedded PNG bytes. A subsequent optional read-only inspection encountered a file-lock tool error after the requested checks; no additional editing was attempted. Both verification desktops were deallocated and all returned receipt hashes matched. The earlier About-dialog tool exception did not establish close/reopen proof; the second session supplies that evidence.

These observations apply to the synthetic merged-table fixture and tested versions. Physical second-device Proton, continuous spoken VoiceOver and fresh-user qualification remain separate checks.


## Native recovery regression and signing setup

A packaged-app check reproduced a deadlock after WebKit terminated with an unposted reply: Discard Draft called the closed editor and prevented reopening. The host now clears the unavailable draft state, explains that unposted text was lost, and retains the completed recovery copy independently of the failed session. Opening a new document must not delete it. The default WebKit suite includes this native workspace regression using isolated recovery and Keychain storage, plus independent inspection of the recovered DOCX. Its deterministic delegate callback is not a substitute for the packaged process-termination check.

Signed builds accept an optional `SUPERDOC_LOCAL_SIGN_KEYCHAIN` path for an authorized release Keychain and explicitly request Apple timestamps. Notarization can use `SUPERDOC_LOCAL_NOTARY_PROFILE`, or the dedicated team API credential variables `SUPERDOC_LOCAL_NOTARY_KEY`, `SUPERDOC_LOCAL_NOTARY_KEY_ID` and `SUPERDOC_LOCAL_NOTARY_ISSUER`. Key files stay outside the repository. The [update feed](../updates/README.md) is prepared but advertises no binary until qualification passes.


Packaged native verification after rebuilding the public source terminated the unique SuperDoc Local WebContent process with a synthetic unposted reply. The error explicitly reported the unavailable reply, and Try the Review Example reopened successfully without a stale draft dialog. Update menu validation disabled automatic checks in an unconfigured preview and Install Downloaded Update when no installation was pending. The Developer ID signed artifact still requires its own repeat of these checks.

The native regression also injects a delayed export failure during Save, delivers termination, and attempts late bridge messages. It checks the unchanged source digest, retained checkpoint, unavailable draft notice and successful document replacement. This injection is not a claim that a real engine export failed.

For this revision, bootstrap and the universal native build passed, file/encrypted-recovery tests passed, and the full WebKit suite passed with the native interrupted-Save regression. The actual packaged WebContent termination check above used an ad hoc build. Notarization and the remaining physical-device, updater, spoken-accessibility and fresh-user gates are not established by these results.


The signed preview pass prompted a final conversation-layout correction: replies retain native ordered-thread semantics with no visual numbering and show author/date metadata. Change navigation is hidden on Comments. Switching context clears completed success feedback while preserving actionable errors. The existing WebKit review proof now checks reply timestamps, list styling, navigation visibility and stale-success clearing alongside the original reply/decision/export checks. The full proof and native recovery regression passed after these changes.

## Signed desktop candidate, December 17, 2026

Developer ID build 3 completed local save/readback while Proton sync was paused. Resuming the Mac client updated the same cloud entry and retained its version history. Its downloaded bytes matched the saved file. A separate concurrent web edit produced an explicit Proton Edit conflict copy after a transient stale-revision issue. Both cloud downloads matched the separately recorded local and remote versions. The client returned to Synced. These checks used Proton Drive for Mac 3.2.0 and web 5.2.0 on the same physical Mac. They do not establish second-device behavior or a cold launch with all networking disabled.

The signed export was verified in desktop Word 16.0.20625.20232, saved, closed and reopened. The accepted start time, rejected closing-time change, pending maps change, native reply thread, image and merged table remained. The returned Word file passed independent structure checks and reopened in the Mac WebKit proof. The Word verification desktop was deallocated.

The signed app also refused a read-only write and a competing source edit without replacing the source; both recovery copies retained their review decisions. An online-only file failed safely while the provider was paused, preserving the current unsaved document. Provider errors now explain download/sign-in recovery instead of showing a raw domain code. Repeat this presentation check on the final signed build.

Apple accepted the earlier signed candidates. Those use superseded review navigation and are not the continuous-list handoff. Each submission keeps an immutable app/archive snapshot and its source/tool metadata. `scripts/notarize-mac.sh --resume build/releases/SUBMISSION` waits for the existing submission, verifies Apple's archive digest, staples a fresh extraction of that accepted archive, and verifies the final ZIP. Never substitute the current build/macos app or resubmit only to restart the queue. Signing alone does not establish notarization, fresh-user Gatekeeper acceptance or updater qualification.

After the provider-guidance change, all four synthetic corpus fixtures passed again, including native interrupted-Save recovery on every fixture. The actual signed-export Word return file also reopened in the WebKit proof with both comments and the pending logical revision. File/recovery checks passed. These source checks do not replace the final signed-candidate UI and distribution checks above.

## Continuous review list

The review panel now uses one continuous vertical list. This supersedes the earlier paginated preview and its category-specific More controls. TanStack Virtual Core 3.22.1 measures variable-height rows and limits mounted cards while retaining focused and selected items. The application still owns drafts and presentation; native SuperDoc controllers own document identities and mutations.

The existing WebKit proof now checks scrolling through both lists, distant controller selection, non-overlapping cards, bounded mounting, logical accessibility positions, keyboard Home/End/reverse Tab and draft/focus retention while scrolling. Native rendering checks require an unlocked Mac and a visible proof window. The proof reports a hidden-window prerequisite separately from an editor failure.

A signed local prototype passed a manual reply, accept, reject and Save a Copy loop. Independent DOCX inspection retained the reply and intended revision state.

On December 17, 2026, the continuous-list native suite passed at 900/75%, 1120/100%, 1440/125% and 1120/200%, using light and dark appearances. The final save/reopen, comment-only dirty tracking, failure injection, blocked-network control and native interrupted-Save recovery checks passed. File and encrypted-recovery tests passed separately.

The dense fixture passed middle/end scrolling in both lists, Home/End, forward/reverse Tab across row boundaries, focused-row retention, distant controller selection, composer/draft retention and non-overlapping variable-height cards. Rendering stayed below the 50-card limit. Its native run completed in 11.52 seconds including load and scripted waits; the recorded change-list script took 1,417 ms including settling waits. These are single local observations on the M4 Max, not pure interaction latencies or performance guarantees.

Tested toolchain: macOS 26.6.2 (25G83), Xcode 27.3 (27C47), Node 24.11.1. Dense fixture SHA-256: `01a0abd21f348cafca7c335b6d0765e484060572679fe52f79858a3d799960dc`. Review-with-image fixture SHA-256: `794f69ece227bd537c9e7a214e8014c20858d4181588bb66ca759ddbd3bc2a9f`.

The checks wait for measured virtual rows before clicking them. This avoids treating a newly opened viewport's initial layout frame as a missing review item. New binary packaging and the interactive release gates above remain separate from these source results.

## Signed updater qualification

An isolated Developer ID signed build 4 downloaded and installed notarized build 8 through Sparkle 2.11.0 and relaunched successfully. Its installed executable digest matched the final archive. A missing download produced a readable Update Error with a working Cancel Update action. The valid archive signature passed; a modified archive failed signature verification. Installation was postponed for an unposted reply and resumed only after an explicit synthetic-draft discard. These tests used a temporary loopback feed, which was removed afterward; they do not establish public-feed delivery.

This check exposed a window-focus issue: Return to Review left the updater above the document. The native host now raises the document when returning to Review or cancelling the unsaved-file guard. Review focuses the retained reply text. The existing native workspace regression opens a second window and verifies document ordering, composer focus and unchanged draft text, then continues its interrupted-Save recovery checks. The complete WebKit/native suite passed after the correction. The corrected signed candidate and public delivery remain separate qualification steps.

## Downloadable Mac preview, version 0.2.0 (9)

The build from source `68c3ae8396f68ba2b93788a4b596883e131358ac` passed Developer ID signing with hardened runtime, Apple notarization, stapling, strict signature verification, extracted-ZIP Gatekeeper assessment and `syspolicy_check distribution` on the test user account. The anonymously downloaded public ZIP matched SHA-256 `c3a8c269be11f17fb923a6eb5073eec1cfa131bc6f169bc670ec8a2e49c811ee` and passed the same signature/ticket checks. This does not establish a fresh-account launch.

The signed build 8 to 9 update downloaded, installed and relaunched. Its installed executable matched the notarized ZIP. In build 9, Return to Review restored the document and focused the retained reply; Cancel preserved posted edits; Save wrote the same selected Proton file. A subsequent independent Proton web download matched the saved bytes. The same cloud entry retained its initial and edited versions. Scope remains desktop client/web on one physical Mac.

## Warm Neutral Mac candidate, 0.2.1

Build 12 comes from `5be5b685a49e`. Apple accepted notarization `4a559a02-369a-4908-a7c3-1fb6e7dbbf86`. The stapled, universal ZIP has SHA-256 `9f58fa59b7f09a3dc80cc6c62a81a649e6fa3faf01f87eaca709c60b1eb88810`. The extracted package passed signature, ticket and Gatekeeper verification on the release Mac. The public GitHub feed still advertises build 9.

- Warm Neutral is the default. Pine and System, Light, and Dark are local preferences. In the native WebKit proof, switching themes retained the reply draft, focus, caret, zoom and scroll. The workspace frame regression verifies the reply composer stays within the app window as the document and draft status appear. Signed build 11 captures of light, dark and Pine use the same 1120 × 800 point window at 2× backing scale. Build 12 suppresses the WebKit Reload menu throughout the editor. The WebKit suite exercises that fallback and the SDK menu’s captured-selection Add Comment action.
- On macOS 26.6.2, signed build 11 opened each 2,941-byte synthetic fixture through the native Finder picker using Proton Drive 3.2.0 and Google Drive 135.0. A posted reply, one accepted change and one rejected change saved back to each selected file, leaving the map-count change pending. Both providers showed the original entry and both versions. Independent web downloads matched Mac files byte for byte, including the original image and review markup. Proton SHA-256 `02351e5c762ee210239137d34177270918d40f8f7460f241e579fe95c01fecc9`; Google SHA-256 `a48109acf2219cd45da10c3213ee304cf0a493264b0e857c2c3aa37d49f829d4`.
- The stapled build 12 reopened each synced fixture through Finder, read back the posted reply, added a further reply, and saved in place. Both providers returned three versions on the existing entry. The latest independent downloads matched the Mac files. Proton SHA-256 `9c558693f469ef0dfdc9b63ac5dacd91e574a10ced34effeca64a6760348626c`; Google SHA-256 `03452dd509615c45ec7460bfaafbc21cf15f81bf41e5af2099f1bda57a6cad1e`.
- In signed build 10, a new Google Drive web revision reached Finder after the document was opened and a reply posted. Save reported the conflict, left the incoming version byte-identical, and retained the pending reply in Save a Copy. Google Drive showed the separately saved recovery file. The file and recovery code is the same in builds 10 through 12.
- Microsoft Word for Windows 16.0.20625.20232 opened the build 10 Proton save, showed the two comments in one thread and only the pending map-count change, and retained the header, image and table. Word saved to a separate DOCX and verified it after reopening. Independent XML inspection passed, and the build 12 WebKit editor reopened the Word-resaved file with both comments and the remaining revision.
- The full native WebKit and workspace suite passed on build 12 source. Native file/recovery tests and the four-fixture corpus passed during the candidate run. The 61-thread, 5,005-logical-change stress fixture mounted 11 list rows. Total scripted elapsed time was 11.6 seconds, including document load and test waits. Build 9 updated to build 11 using the actual signed archive over an isolated loopback feed, then relaunched with the expected executable and editor bundle.

These are desktop client and independent web checks on one Mac. Continuous spoken VoiceOver, an unaided fresh-account session, Intel runtime and physical second-device Proton remain outside the verified scope of this candidate.

Build 13 packages the folded-page butterfly icon and pine check. The source is `458315fe2d9a`. Apple accepted notarization `67bb81ee-4e19-4082-9965-d4239dae1e44`. The stapled ZIP has SHA-256 `55f67dcef9a260685a2f0415b0d98b27fb3661354f13060856b0f72b6a55037d`. The icon was rendered at all ten native sizes and checked at small sizes on light and dark backgrounds. The local ZIP, draft release readback, and packaged icon matched the verified artifacts. The bundled editor and review fixture are byte-identical to build 12. Native file and recovery tests passed. At that stage the public preview and update feed still advertised 0.2.0 build 9.

The [public 0.2.1 preview](https://github.com/superdoc/superdoc-local/releases/tag/v0.2.1) ships build 14 from `5210ac63c62a`. Apple accepted notarization `58cb4f14-4d66-48ce-9e97-ddc1476dcbc8`. The anonymous download matched the stapled archive with SHA-256 `04734993b85bcd02510b18f367ffe55d5f5113d1a87f732efbb162bca8b129b4`. The welcome action is legible in light and dark. Return opened the file picker and Tab reached the review example in the native app. Build 9 upgraded straight to 14 through an isolated signed feed, relaunched, and passed Gatekeeper. Its installed executable, icon and editor resources matched the notarized archive. Build 14 retains the same editor, provider save and recovery code as build 12. The final source passed the WebKit, file and recovery checks and opened the Word-resaved DOCX.

After publication, another signed build 8 to 9 upgrade used the actual public HTTPS feed and GitHub asset. Offer, download, installation and relaunch passed. The installed executable matched the independently downloaded release. No local feed override remained. A clean anonymous source checkout at the candidate commit also completed `./scripts/bootstrap.sh --build-only` successfully.

Continuous spoken VoiceOver was not qualified: the native utility enabled its process, but the control runtime could not retrieve its output window. Speech was temporarily muted to avoid interrupting another application. VoiceOver and its speech preference were restored afterward. Existing keyboard, focus and accessibility-tree checks are separate evidence. A fresh-account and independent unaided-use pass also remain unverified. These limitations are carried in the preview release notes.

On December 17, a separate, untouched build 9 upgraded from the public GitHub appcast and release asset. It installed and relaunched build 14. The installed executable, icon and editor matched the notarized archive, and Gatekeeper accepted the installed app. An anonymous clone of tag `v0.2.1` also bootstrapped successfully and generated the published icon.


## Stable editor updates and the 0.2.2 Mac candidate

The candidate uses SuperDoc 2.41.1. The [first dependency update](https://github.com/superdoc/superdoc-local/pull/3) passed the [automated native qualification](https://github.com/superdoc/superdoc-local/actions/runs/50136263842) and merged automatically. A subsequent [scheduled check](https://github.com/superdoc/superdoc-local/actions/runs/50140868015) found the current pin already matched the stable release.

Apple accepted build 15 from source commit `1ca722447530063fb3828ab4488a5d687c6dbb9c` with notarization ID `63522412-d50a-4c59-9c0b-0fdaeeb2a15e`. The stapled ZIP passed signature and Gatekeeper checks and matched the draft asset with SHA-256 `20678eeeb4c36190798d1dcd3795ae1b34d0d0a8a7c0219be0dd6d8507d41f2a`. The [public preview](https://github.com/superdoc/superdoc-local/releases/tag/v0.2.2) serves that archive. An unauthenticated download matched the signed ZIP byte for byte.

The [candidate Apple Silicon run](https://github.com/superdoc/superdoc-local/actions/runs/50136452961) passed native file and recovery tests, WebKit review, the four-fixture corpus and stress. The 61-thread, 5,005-logical-change fixture mounted 11 rows. The synthetic review export opened in Microsoft 365 Word for Windows 16.0.20625.20232. After saving and reopening in Word, the reply, accepted start time, rejected closing time, pending map-count change, header, table and image remained. Independent DOCX checks passed before and after Word. The input SHA-256 was `4471cecb5c5d84fd60f3b159aff32c83d8e381e5718fffd36d394b02b0996c26` and the Word-resaved SHA-256 was `b1e8a5a063670778361c04ca99d2c255fa004052f085dd3b6d611484fdce7fe9`.

The [Intel runtime check](https://github.com/superdoc/superdoc-local/actions/runs/50140261647) passed on macOS 15.8.3. Its test harness waits for the virtualized reply control before injecting a failure. The production editor bundle stayed byte identical.

- Build 15 reopened the Word-resaved synthetic DOCX with its reply, accepted and rejected results, pending map-count change, table and image.
- Build 15 saved the review DOCX through Finder to each original provider entry. Proton displayed both revisions and an independent web download matched the Mac file with SHA-256 `7cbaf18a2954da61bb427126a40a6fa98b130953933d6aaadd5a5d3b72f33c5e`. Google Drive returned prior and new revisions on the original entry and the new cloud SHA-256 matched the Mac file, `0587af9d66f1294807553f8550a363b26382e8e942a2185f893eb4d966a62929`. An online-only Proton fixture downloaded and opened through Finder while the provider was connected.
- An incoming Google Drive revision synced to the selected file before Save. The app refused the overwrite, preserved the incoming bytes and saved the pending reply in a separately verified copy. A read-only DOCX also kept the pending decision and saved it to a copy.
- An isolated signed Sparkle feed upgraded the published build 14 to build 15, relaunched and passed Gatekeeper on the test account. The installed executable and editor matched the notarized ZIP. Keyboard navigation from launch to the review example passed. Public builds 9 and 14 also upgraded to 15 through the live HTTPS feed and public ZIP. Both relaunched. The installed executable and editor matched the public archive and Gatekeeper accepted the result.

This Mac preview ships with the single-Mac provider and tested document results above. Fresh-account first use and physical second-device Proton sync remain open. Spoken VoiceOver was skipped for this preview. Prior tests of a provider-unavailable open used the builds recorded above.


## 0.2.3 update checks

Apple accepted notarization `2b30442f-e4f0-4c16-b208-baf6762db194` for build 16 from source commit `1f2e0d507323460a853e75bc1db652bf0a14c660`. The universal, stapled ZIP has SHA-256 `ae2e1f0e00b57330b77d4f9f74ed272c0dbe028b4e543ed367b9266f80d77a0f`. Its bundled editor matches 0.2.2 byte for byte.

The update configuration requests a feed on launch with clean app preferences in an isolated test copy. An existing opt-out still suppresses automatic checks. The final signed archive enables checks by default, and a signed-build update dialog offers manual installation without an automatic installation option.

An isolated Sparkle upgrade from public build 15 used the signed build 16 ZIP. An unavailable download left the document and reply open. After a successful download, **Return to Review** restored the unfinished reply and its focus. Posting that reply led to the unsaved document prompt. **Cancel** preserved the edit, and after saving a DOCX copy the upgrade installed and relaunched. The installed app matched the signed archive and passed Gatekeeper. Independent DOCX inspection found the posted reply in the saved copy. Build 16 reopened that DOCX and showed the reply in the original thread.


## 0.2.4 Pine and About

Apple accepted notarization `456a501f-687b-4516-b28c-8891c5a61285` for build 17 from source `5cee3b13c6e943160e1fc40ba2d2193d53c0d843`. The universal, stapled ZIP has SHA-256 `5806cd7189eec3245ec059c505df37281a671b4afa8d1c7e28fd67876554b781`. An anonymous download matched the tested archive and passed signature, staple, and Gatekeeper checks.

[Mac qualification](https://github.com/superdoc/superdoc-local/actions/runs/50156453163) verified the native Accent menu, light and dark changes in the toolbar and Review pane, the unchanged Word page, draft retention, and the bundled versions in the About window. The release keeps SuperDoc editor SDK 2.41.1 and DOCX Engine 0.40.0.

Build 16 upgraded to the signed build 17 on an isolated Sparkle feed. **Return to Review** left the unfinished synthetic reply in place. After clearing that test draft, the update installed and relaunched. About showed the app version, both bundled versions, the first launch time, and both GitHub links.

## 0.2.5 First save, toolbar, and image insertion

[Mac preview 0.2.5](https://github.com/superdoc/superdoc-local/releases/tag/v0.2.5) ships build 18 from source commit `37aa221fc3aa`, with editor 2.41.1 and DOCX Engine 0.40.0. Apple accepted notarization `7ffe1646-b9b6-4d61-b2ee-a8da32a1cb35`. The public ZIP matched the notarized archive with SHA-256 `956af8dd44eaa2393bb42d85fe8ab0db68b55f6f9f54e7d76d2d1f5c71916b95`.

The signed app saved the review example to the Proton Drive Finder folder, then saved to the same file after native PNG and JPEG insertion, a reply, and two review decisions. A Proton web download matched the saved bytes and the Drive entry retained its earlier versions. A simulated competing write preserved the incoming file and Save a Copy retained the pending decision. Word for Mac 16.115.3 saved a copy that reopened with both images, the reply, and the pending change.

The [native qualification](https://github.com/superdoc/superdoc-local/actions/runs/50187699056) passed the WebKit, file, recovery, corpus, and dense review checks. The signed build 17 to 18 upgrade installed and relaunched using an isolated feed. The native scrollbar test verified the toolbar was anchored on a multipage file. Physical trackpad momentum and physical second-device Proton sync remain open.

## 0.2.6 Trackpad scrolling

[Mac preview 0.2.6](https://github.com/superdoc/superdoc-local/releases/tag/v0.2.6) ships build 19 from source commit `4f5fe5ebac2d`, with editor 2.41.1 and DOCX Engine 0.40.0. Apple accepted notarization `6a5b5191-ef01-4a4b-b7c4-6cb54a044594`. The ZIP SHA-256 is `ba1c1d9ab4be4750ff6f460e0ad5db4762e4d039d0a9afc31fa2060d05f3e666`.

A physical trackpad retest confirmed that the toolbar stays in place. Native WebKit checks confirmed toolbar and Review alignment at four window sizes and zoom settings. A 200% zoom check confirmed the document still pans and scrolls with Review open. The signed build 18 to 19 upgrade installed and relaunched from an isolated feed.

## 0.2.7 Open a recovery copy

[Mac preview 0.2.7](https://github.com/superdoc/superdoc-local/releases/tag/v0.2.7) ships build 20 from source commit `29b4c8394d3e`, with editor 2.41.1 and DOCX Engine 0.40.0. Apple accepted notarization `358b5e27-c82a-4d8e-b3b1-c9464faabaa0`. The ZIP SHA-256 is `cb14fa109d17faf1e425b2a29a68d06f541235374c67bd7d5a101ede017b8b03`.

The native recovery prompt shows **Unsaved edits found** and **Open Copy**. The signed app displayed the approved wording. A synthetic checkpoint was still available after Cancel, and Open Copy followed by Save a Copy produced a valid DOCX with its review markup. The signed build 19 to 20 upgrade installed and relaunched from an isolated feed.

## 0.2.8 Larger Dock icon

[Mac preview 0.2.8](https://github.com/superdoc/superdoc-local/releases/tag/v0.2.8) ships build 21 from source commit `5502c7a1a4a8`, with editor 2.41.1 and DOCX Engine 0.40.0. Apple accepted notarization `672ebbb6-503b-4c05-9d23-33c9e65031bb`. The ZIP SHA-256 is `d548634b97148c0370fcc58a062850d7461399ab1401fff590c12c6920816b4e`.

The folded page, butterfly, and pine check are enlarged on a transparent canvas. The packaged icon matched the approved preview and includes all ten native sizes. The bundled editor and review example matched the 0.2.7 files byte for byte. The signed build 20 to 21 upgrade installed and relaunched from an isolated feed.


## 0.2.9 Dock icon

[Mac preview 0.2.9](https://github.com/superdoc/superdoc-local/releases/tag/v0.2.9) ships build 22 from source commit `40a8d8efe674`, with editor 2.41.1 and DOCX Engine 0.40.0. Apple accepted notarization `8a87e0c4-c474-45ed-a926-efc23c37d000`. The ZIP SHA-256 is `1b4bb25610c49cbf37509187e90fe1511d689ad4c27dd3dc51fe2ee5b0d12585`.

The white rounded tile holds a larger SuperDoc butterfly and pine check. The signed icon matched the approved artwork at all ten native sizes. The bundled editor and review example matched 0.2.8 byte for byte. File and encrypted recovery tests passed. The signed build 21 to 22 upgrade installed and relaunched from an isolated feed with a payload identical to the notarized archive. An anonymous download matched that archive and passed Gatekeeper.
