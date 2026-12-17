# Scripts & Release Pipeline Rules

- **Inside-out signing (`build.sh`, `notarize-release.sh`)**: Strip extended attributes (`xattr -cr`) before signing; sign nested binaries first (`Sparkle.framework` `Installer.xpc`, `Downloader.xpc`, `Autoupdate`, `Updater.app`, `Sparkle.framework`, `MicProHiFiAudio.driver`, `liblc3.dylib`, `MicProBatteryReader`), then `.app`, then `.dmg`. Copy bundles with `ditto` (never `cp -R`) to preserve code signatures and symlinks.
- **Keychain propagation**: Always pass `MICPRO_KEYCHAIN` and `MICPRO_ADHOC` from `build.sh` into `./Driver/build-driver.sh` so CI runner temporary keychains and ad-hoc builds never fall back to the wrong identity.
- **Sparkle appcast (`generate-appcast.py`)**:
  - `CFBundleVersion` (`git rev-list --count HEAD`) must strictly increase on every release so Sparkle detects the update.
  - `CHANGELOG.md` must contain a `## <VERSION>` section matching `VERSION` before tagging, or release notes fall back to a generic line.
  - Always verify published releases end-to-end: `shasum -a 256 -c SHA256SUMS.txt`, `xcrun stapler validate`, `spctl --assess`, and `sign_update --verify`.
- **Offline tests (`test-public.py`)**: Several test suites compile explicit subsets of `Sources/*.swift`. Whenever you split or move types across files in `Sources/`, update `test-public.py` and re-run `python3 scripts/test-public.py`.
