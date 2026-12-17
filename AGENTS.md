# Mic Pro Powerpack — Agent Rules

- **Targets & CI parity**: Local dev may run macOS 26/27 Tahoe (Swift 6.2+), but CI compiles on `macos-15` (Xcode 16 / Swift 6.0, `-target arm64-apple-macos15.0`). Gate every macOS 26+ API (`.glassEffect`, `.sharedBackgroundVisibility`) with `#if compiler(>=6.2)` AND `if #available(macOS 26.0, *)`.
- **Hygiene gate (`ci.yml`)**: Every text file is scanned for private keys, `sk-*` tokens, and CJK characters (`[\u4e00-\u9fff]`). Keep all repo copy, comments, and docs clean English; never commit tokens or `.env` files.
- **Pre-push verification** (run all before pushing `main`):
  - `python3 scripts/test-public.py`
  - `python3 scripts/generate-appcast.py --self-test`
  - `node --test workers/eink-ai-proxy/test/worker.test.mjs`
  - `MICPRO_ADHOC=1 MICPRO_REQUIRE_LIBLC3=1 ./build.sh`
  - `(cd website && npx tsc --noEmit && npm run build)`
- **Release checklist**: Bump `VERSION`, add matching `## <version>` bullets to `CHANGELOG.md`, sync `website/src/data/powerpack.ts` + `website/src/worker.ts` fallback/cache keys, push `main`, then push annotated tag `v<version>` (`release.yml` notarizes & publishes DMG/ZIP/appcast/release-meta). Never ship unsigned release tags.
- **Folder guides**: Read the nearest `AGENTS.md` in `Sources/`, `Driver/`, `website/`, `workers/`, and `scripts/` before editing files there.
