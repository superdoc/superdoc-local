# Mac update feed

The release feed is [appcast.xml](https://raw.githubusercontent.com/superdoc/superdoc-local/main/updates/appcast.xml). It advertises the notarized Mac preview, version 0.2.1 build 14, and keeps the 0.2.0 entry. Signed upgrades from build 4 to 8, from 8 to 9, and from 9 to 14 passed using isolated local feeds. A missing download failed safely. Separate upgrades from build 8 to 9 and build 9 to 14 passed against the public feed and release assets, including download, installation, relaunch and comparison of the installed executable.

Source builds keep updates unconfigured. For a release, provide `SUPERDOC_LOCAL_UPDATE_FEED` and `SUPERDOC_LOCAL_UPDATE_KEY` during the build. The feed URL is public; the EdDSA public key belongs in the app. Keep its private signing key in the release operator's Keychain, outside this repository. Automatic checks default off, and system profiling and automatic downloads are disabled.

The [stable SuperDoc workflow](../.github/workflows/stable-superdoc.yml) checks npm's promoted `latest` editor version twice per hour. It opens a dependency PR with an exact pin and lockfile, runs the native Mac checks, and merges the tested commit only while the pin and base are current. A failed build, unavailable native runner, or registry error leaves the passing pin on `main`. Use GitHub Actions to inspect or rerun the checks. For an Intel smoke test, dispatch the same workflow on the candidate ref with `verify_intel` enabled. The Intel job runs the native file, recovery and WebKit tests independently of the scheduled updater. Signed Mac packages and appcast changes use the release steps below.

After `scripts/notarize-mac.sh` succeeds, use the pinned Sparkle `generate_appcast` tool under `build/vendor/sparkle/bin/` to prepare the update entry and archive signature. Preserve existing entries, match the archive URL to the GitHub release asset, and confirm its version, minimum macOS version, signature and byte length. Keep generated candidates under ignored `build/` until reviewed. Never advertise an ad hoc or unnotarized archive.

Before publishing an entry, exercise an older/newer signed build upgrade, unsaved document and reply protection, cancelled installation, and rejected or unavailable downloads. Read back the published feed and asset, then verify Check for Updates against those actual destinations. The feed contains release metadata only, with no document or user data.

Use `SuperDoc-Local-mac.zip` for the installer asset. Link directly to the versioned ZIP from the README, and link separately to the release notes and checksum. GitHub's `/releases/latest` routes skip prereleases. Before sharing a preview download, check that its versioned link works without a GitHub session and that the downloaded archive matches the notarized ZIP.

See [release checks](../docs/release.md), [privacy](../docs/privacy.md) and Sparkle's [publishing guide](https://sparkle-project.org/documentation/publishing/).
