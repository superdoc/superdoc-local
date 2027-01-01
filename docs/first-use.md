# SuperDoc Local for Mac

Open a Word document, review it offline, and save it back to the same file.

## Try it

1. Choose **Try the Review Example** in the welcome window.
2. Use **Save Example…** and choose a folder. The app switches the example to your new file so you can keep editing and saving in the same window.
3. Open **Review**. Reply to the comment, accept the proposed start time, reject the closing-time change, and leave the map-count change pending.
4. Press **⌘S**. **Saved** confirms the file was written and read back.
5. Open the saved DOCX in Word to continue working there.

Your first comment, reply or switch to Suggesting asks for your reviewer name. Word shows it next to your comments and changes. Choose **SuperDoc Local → Reviewer Name…** to change it. Comments and changes you already added keep the earlier name.

Comments and Changes live in the same custom panel. Selecting marked text opens its corresponding item. Selecting a panel item shows its passage without closing Review. Comments include their replies; post a reply before saving it into the Word file. Select text, then use Add Comment in Review or in the context menu to start a new thread.

Review scrolls vertically through the full list. Its header and reply composer stay outside the scrolling queue. Long lists render a small window of cards while keeping keyboard access to every item. Closing Review preserves your unfinished reply. Unposted drafts are held in memory only; quit and file switching ask before discarding them.

If the editor crashes, unposted reply text is lost. The app explains this and keeps Recover Edits and opening files available. Completed recovery copies remain available when you open another document.

Use **⌃⌘R** to toggle Review. Tab moves through its controls, Space activates a focused decision, and Escape closes the panel.

You can open your own DOCX with **Open Word Document**, **⌘O**, drag and drop, or Finder’s **Open With** menu.

Use **Insert Image** in the toolbar to choose a local PNG or JPEG. The image is embedded when you save the DOCX.

## Choose an appearance

Choose **View → Appearance** for System, Light, or Dark. **View → Accent** switches between Warm Neutral and Pine. Pine tints the toolbar, file header, and Review pane. Your page, zoom, and unfinished replies stay in the editor.

Choose **SuperDoc Local → About SuperDoc Local** for the app build, bundled SuperDoc editor SDK and DOCX Engine versions, and links to both repositories. Last update shows when you first opened this build on this Mac.

## Use a file from Proton Drive or Google Drive

In Finder, make the DOCX available offline using your drive client. Press **⌘O**, choose the file under Locations, edit it, and press **⌘S**. **Saved** confirms the Mac file. Your drive app shows its own sync status when you reconnect.

If another application or device changes the original, the editor can refuse the save. Use **Save a Copy** to keep your current work in a separate DOCX. When Proton creates a conflict copy, keep both files until you have reviewed the changes.

## Privacy and saving

The app edits your selected file on your device without a SuperDoc account. It bundles its editor assets and blocks remote editor requests. Each drive client handles its own sync and storage. The saved DOCX retains comments and tracked-change author information.

Save explicitly with **⌘S** as you work. Encrypted recovery is enabled by default. If you see **Unsaved edits found**, choose **Open Copy** to review your edits, then use **Save a Copy** to keep it as a Word file. Your most recent edits may be missing. Use File → Recover Edits to check manually. The app menu includes recovery and update controls. **Save a Copy** preserves a separate file and keeps the original document open.

## Build on it

The [README](../README.md) contains the build commands. The [architecture](architecture.md) describes the editor bridge and native file handling. The [privacy note](privacy.md) explains the storage boundary. The [release record](release.md) lists tested workflows and remaining release checks.
