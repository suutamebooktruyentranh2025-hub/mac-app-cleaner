# GitHub Actions & Native Auto-Update Design

- **Date:** 2026-12-23
- **Status:** Approved (autonomous selection via `/auto-dev`)
- **Repository:** `suutamebooktruyentranh2025-hub/MacAppCleaner`
- **Reference:** `antigravity-quota-pulse` & `televault-desktop`

## 1. Goals

1. Automate unit testing, Release `.app`/`.dmg` packaging, and GitHub Releases publishing via GitHub Actions whenever a `v*` tag is pushed (plus manual `workflow_dispatch` and PR CI checks).
2. Integrate native macOS auto-update via GitHub Releases API directly inside `MacAppCleaner` so users receive update prompts, inspect release notes, download `.dmg` with live progress, and replace/relaunch `/Applications/MacAppCleaner.app` with one click.

## 2. Considered Approaches

| Option | Description | Trade-offs |
| --- | --- | --- |
| **A** | Third-party Sparkle framework | Requires external dependency, EdDSA key management, appcast XML hosting, and Xcode/SPM binary framework configuration. Overkill compared to sibling repos. |
| **B** | Manual check-only opening GitHub Releases URL | Low friction, no automatic download/install/relaunch UX. |
| **C (Selected)** | Direct native Swift GitHub Releases Auto-Updater (matching `antigravity-quota-pulse` & `televault-desktop`) | Zero external dependencies, strict URL/filename validation, streaming download with progress, `hdiutil` + `ditto` + `xattr -cr` + detached relaunch, and full `XCTest` coverage. |

## 3. CI/CD Architecture

### Build Scripts
- `scripts/build-app.sh`:
  - `APP_VERSION="${APP_VERSION:-1.0.0}"` (strips leading `v`), written to `CFBundleShortVersionString`.
  - `APP_BUILD="${APP_BUILD:-${GITHUB_RUN_NUMBER:-1}}"`, written to `CFBundleVersion`.
  - Passes `DMG_FILENAME` through to `scripts/build-dmg.sh` and reports the actual output DMG path.
- `scripts/build-dmg.sh`:
  - `DMG_FILENAME="${DMG_FILENAME:-$APP_NAME.dmg}"` so `DMG_PATH="$BUILD_DIR/$DMG_FILENAME"`.
  - Keeps default local output at `build/MacAppCleaner.dmg`.

### Workflow (`.github/workflows/build.yml`)
- Triggers: `workflow_dispatch`, `push.tags: ["v*"]`, `pull_request.branches: ["main"]`.
- `build` job on `macos-latest` (`permissions: contents: read`):
  - Checks out repo, logs `swift --version`, caches `.build`, runs `swift test`.
  - Computes `version` (`${GITHUB_REF_NAME#v}` for `v*` tags, else `1.0.0`) and `arch` (`uname -m`).
  - Builds Release bundle & DMG via `APP_VERSION="$VERSION" DMG_FILENAME="MacAppCleaner-${VERSION}-${ARCH}.dmg" ./scripts/build-app.sh`.
  - Uploads `build/*.dmg` artifact (`MacAppCleaner-<arch>`).
- `release` job on `ubuntu-latest` (`if: startsWith(github.ref, 'refs/tags/v')`, `needs: build`, `permissions: contents: write`):
  - Sparse-checks out `release-notes`, downloads artifacts into `installers`.
  - Uses `release-notes/<tag>.md` if non-empty, otherwise `generate_release_notes: true`.
  - Publishes via `softprops/action-gh-release@v2`.

## 4. Native Auto-Updater Architecture

### `MacAppCleanerKit/Services/AppUpdateService.swift`
- Models (`Sendable`): `ReleaseAsset`, `GitHubRelease`, `UpdateCheckResult`, `UpdateDownloadProgress`, `AppUpdateError`.
- Security:
  - `validateDownloadURL(_:)` enforces `https://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/download/...` and rejects `..` traversal.
  - `sanitizeDownloadFileName(_:)` enforces a plain `.dmg` filename without slashes, backslashes, `..`, or null bytes.
- Versioning & asset resolution:
  - `isNewerVersion(remote:local:)` compares semantic versions ignoring leading `v`/`V` and pre-release suffixes.
  - `resolveDownloadAsset(from:arch:)` prefers exact arch match (`arm64`/`aarch64` vs `x86_64`/`x64`/`intel`), then compatible universal `.dmg`.
- Network & installation:
  - `checkForUpdates(currentVersion:arch:session:)` fetches `releases/latest`, maps HTTP `403` to `.rateLimited` and `404` to `.noReleaseFound`.
  - `downloadUpdate(from:fileName:session:onProgress:)` streams bytes via `URLSession.bytes(for:)` into temp directory with 16KB buffered writes and throttled progress callbacks.
  - `installUpdateAndRelaunch(dmgURL:targetApplicationsDir:)` mounts DMG via `hdiutil`, finds `.app`, detaches in `defer`, replaces app in `/Applications` using `ditto`, clears quarantine with `xattr -cr`, spawns detached `sh -c` wait-and-relaunch (`open -n`), and exits.

### App UI (`Sources/MacAppCleaner/`)
- `ViewModels/AppUpdateViewModel.swift` (`@Observable @MainActor`): manages `.idle`, `.checking`, `.upToDate`, `.available`, `.downloading`, `.installing`, `.error`, plus silent launch check (2s delay) and manual check.
- `Views/Components/UpdateModalView.swift`: native macOS modal (`width: 480`) matching `PermissionGuideModal` styling with progress bar, changelog, retry, manual DMG fallback, and GitHub Releases link.
- `Views/MainView.swift`: clickable version badge with update indicator dot in sidebar header, update button in sidebar footer, `.sheet` presentation, and `.task` launch check.
