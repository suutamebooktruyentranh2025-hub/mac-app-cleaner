# GitHub Actions & Native Auto-Update Implementation Plan

- **Spec:** [2026-12-23-github-actions-and-auto-update-design.md](../specs/2026-12-23-github-actions-and-auto-update-design.md)
- **Date:** 2026-12-23

## Ordered Steps

1. **Parameterize Build Scripts & Add GitHub Actions Workflow**
   - Update `scripts/build-app.sh` to support `APP_VERSION`, `APP_BUILD`, and `DMG_FILENAME`.
   - Update `scripts/build-dmg.sh` to support `DMG_FILENAME` (default `MacAppCleaner.dmg`).
   - Add `.github/workflows/build.yml` (`build` on `macos-latest`, `release` on `ubuntu-latest` for `v*` tags).

2. **RED — Write Failing `AppUpdateService` Tests**
   - Create `Tests/MacAppCleanerTests/AppUpdateServiceTests.swift` covering version comparison, architecture asset resolution, download URL validation, filename sanitization, and `URLProtocol`-mocked API responses (200 newer, 200 up-to-date, 403 rate limited, 404 not found).
   - Run `swift test --filter AppUpdateServiceTests` and confirm RED failure.

3. **GREEN — Implement `AppUpdateService`**
   - Create `Sources/MacAppCleanerKit/Services/AppUpdateService.swift`.
   - Run `swift test --filter AppUpdateServiceTests` and confirm GREEN.

4. **Implement ViewModel, Modal UI & Sidebar Integration**
   - Create `Sources/MacAppCleaner/ViewModels/AppUpdateViewModel.swift`.
   - Create `Sources/MacAppCleaner/Views/Components/UpdateModalView.swift`.
   - Update `Sources/MacAppCleaner/Views/MainView.swift` to wire launch check, clickable version pill, footer update button, and modal sheet.

5. **Review & Verify**
   - Review `git diff` and new files for Swift 6 concurrency safety, security, and YAML validity.
   - Fix any Critical/Important findings.
   - Run `swift test && ./scripts/build-app.sh && git status -sb`.
   - Leave `git commit` and `/Applications` replacement for user confirmation.
