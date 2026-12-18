# Review UX acceptance

The custom panel is the only review interface. Set `ui.comments: false`; never reveal built-in bubbles as a navigation fallback. Use pinned v2 public controllers, native thread identities, story-qualified revision targets and settled mutation receipts.

## Interaction contract

- Review opens/closes one panel. Marked text selects its item; panel items show the corresponding passage without closing the panel.
- Preserve explicit zoom and the visible passage during panel expansion. Fit Width follows available canvas space.
- Keep the header, category tabs and composer reachable. Review is one continuous vertical list, with no page or More buttons. Virtualize long lists with no more than 50 mounted cards, retaining focused and selected rows. Measure variable-height threads and keep logical list positions available to accessibility tools.
- Keep actions separate from author metadata, wrap long names and retain stable keyed controls during updates.
- Keep one native file header and one responsive formatting toolbar. Open the SDK menu for document actions and route Add Comment to the custom panel. Editor chrome has no WebKit Reload action.
- Keep the toolbar and Review anchored at document scroll boundaries. Test a two-finger swipe at both horizontal edges and a vertical scroll with momentum with Review open. Check that a wide, zoomed document still pans within its scroll bounds.
- Keep the reply composer inside the visible window. The native window owns its size while opening files, showing status, and toggling Review.
- Appearance and accent changes update the open editor in place. Verify a selected passage, explicit zoom, scroll, and a focused unfinished reply. Use the same synthetic DOCX for light and dark captures.
- Preserve unfinished replies across thread/tab/panel changes. Failed replies keep their text. Native quit, switching and updates confirm before discarding a draft.
- Return to Review from an installation guard brings the document window in front and focuses its retained draft. Cancelling the unsaved-document guard also brings the document forward. A second native window must not obscure the work the user chose to return to.
- Unposted drafts are memory-only and are not saved in DOCX or recovery. Posted replies follow normal save and recovery rules.
- Respect disabled/pending actions, serialize mutations, show specific failures and ignore obsolete results after disposal.
- Keep partial loading distinct from a final empty queue and final totals. Do not infer atomic change groups from authors or timestamps.

## Regression checks

Use the commands in [the release record](release.md). The native WebKit proof drives the custom reply/Accept/Reject controls, export and reopen. It checks captured-selection creation, thread lifecycle, draft/focus retention, bounded geometry and explicit integration fault injection. The dense fixture scrolls through the middle and end of both lists, checks keyboard movement across virtual boundaries and a header decision without changing body/footer revisions. Generate it with `python3 scripts/dense-fixture.py`. Scroll timing includes explicit settling waits and must not be reported as pure interaction latency.

Test minimum/normal/wide windows, light/dark, 75/100/125/200% editor zoom, lower-page threads, keyboard navigation, long author names and repeated toggles. Test View → Toggle Review, Tab, Space, Escape and selection preservation. Verify the actual native build; browser-only layout is insufficient. Keep the Mac unlocked and the proof window visible. A hidden session can suspend WebKit rendering; a render timeout in that state does not establish an app regression or a successful check.

Continuous VoiceOver spoken review and unaided first use are separate manual release checks. Native accessibility-tree inspection does not establish either. Keep unverified checks visible in the release record.

The December 17 continuous-list run passed the four-size/zoom native matrix and dense 61-comment/5,005-change checks. The dense check uses relative list positions when asserting middle scrolling, so it covers both short comment directories and thousands of changes. New viewport controls are awaited until measured, with a bounded failure deadline. See the release record for toolchain, fixture hashes and distribution holds.

Use only synthetic fixtures and captures in public reports. Local quickstarts have no telemetry or analytics. Performance observations must identify hardware, versions, task and waits; do not treat a total scripted run as a pure load-time measurement.


## Native editor termination

The default WebKit suite also runs the production native workspace with an isolated recovery directory and temporary Keychain service. It posts a synthetic reply, waits for an encrypted checkpoint, creates an unposted draft, and deterministically delivers the WebKit termination delegate callback. The host must clear unavailable draft state, expose recovery, retain the completed checkpoint, and allow opening a new document without deleting that copy. The recovered DOCX is independently inspected for the posted reply and absence of the unposted draft. This deterministic callback proof is separate from terminating the actual packaged app’s WebContent process.

The same native regression now interrupts a pending export before delivering termination, then attempts late dirty/draft messages from the old bridge. The source must remain unchanged, the crash explanation must remain actionable, and replacement must retain the last completed checkpoint. The export error is explicit test fault injection, separate from a real engine failure.


The signed preview pass prompted a final conversation-layout correction: replies retain native ordered-thread semantics with no visual numbering and show author/date metadata. Change navigation is hidden on Comments. Switching context clears completed success feedback while preserving actionable errors. The existing WebKit review proof now checks reply timestamps, list styling, navigation visibility and stale-success clearing alongside the original reply/decision/export checks. The full proof and native recovery regression passed after these changes.

## Provider availability and signed desktop checks

An actual online-only synthetic Proton file, confirmed dataless in Finder, refused to open while Proton sync was paused. The current editor, unsaved decisions and Save a Copy action remained available. The initial raw provider error prompted explicit availability/sign-in guidance. File tests cover direct and wrapped provider errors. Repeat the provider error check on the final signed candidate.

Signed build 3 also retained edits after an incoming synced source change and after a read-only write refusal. Both Save a Copy results were inspected independently. With sync paused, a saved local edit and a separate web upload produced a Proton Edit conflict copy after resumption. Downloads of both cloud entries matched the two recorded input hashes. This was the desktop client and web app on one Mac, not a physical second-device test or a whole-Mac network outage.

The 0.2.1 appearance candidate repeated file selection, reply, accept, reject and save with the installed Proton and Google Drive clients. At normal window size the signed build displays the full reply composer in a 2240 × 1600 native capture. Its source regression checks window geometry, a hidden browser-default menu, keyboard navigation and the context-menu Add Comment action. Both providers retained the same entry and its earlier version. The independent web downloads matched the local DOCX bytes. A Google Drive revision uploaded while the document was open reached Finder before Save. The app preserved the incoming version and saved the attempted reply to a separate copy. See the release record for build-specific evidence and pending manual checks.
