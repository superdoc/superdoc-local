# Mac update feed

The release feed is [appcast.xml](https://raw.githubusercontent.com/superdoc/superdoc-local/main/updates/appcast.xml). It is initially empty. No downloadable release is advertised until its notarized archive and update path pass qualification.

Source builds keep updates unconfigured. For a release, provide `SUPERDOC_LOCAL_UPDATE_FEED` and `SUPERDOC_LOCAL_UPDATE_KEY` during the build. The feed URL is public; the EdDSA public key belongs in the app. Keep its private signing key in the release operator's Keychain, outside this repository. Automatic checks default off, and system profiling and automatic downloads are disabled.

After `scripts/notarize-mac.sh` succeeds, use the pinned Sparkle `generate_appcast` tool under `build/vendor/sparkle/bin/` to prepare the update entry and archive signature. Preserve existing entries, match the archive URL to the GitHub release asset, and confirm its version, minimum macOS version, signature and byte length. Keep generated candidates under ignored `build/` until reviewed. Never advertise an ad hoc or unnotarized archive.

Before publishing an entry, exercise an older/newer signed build upgrade, unsaved document and reply protection, cancelled installation, and rejected or unavailable downloads. Read back the published feed and asset, then verify Check for Updates against those actual destinations. The feed contains release metadata only, with no document or user data.

See [release checks](../docs/release.md), [privacy](../docs/privacy.md) and Sparkle's [publishing guide](https://sparkle-project.org/documentation/publishing/).
