import Foundation
import AppKit
import Observation
import MacAppCleanerKit

enum UpdateUIStatus: Equatable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case available(UpdateCheckResult)
    case downloading(UpdateCheckResult, UpdateDownloadProgress)
    case installing(UpdateCheckResult)
    case error(message: String, update: UpdateCheckResult?, downloadedDMGURL: URL?)
}

@Observable
@MainActor
final class AppUpdateViewModel {
    var status: UpdateUIStatus = .idle
    var isShowingUpdateModal: Bool = false
    var availableUpdate: UpdateCheckResult?
    private var hasCheckedOnLaunch: Bool = false

    func checkForUpdatesOnLaunch() async {
        guard !hasCheckedOnLaunch else { return }
        hasCheckedOnLaunch = true

        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled else { return }

        do {
            let result = try await AppUpdateService.checkForUpdates()
            if result.hasUpdate {
                availableUpdate = result
                status = .available(result)
                isShowingUpdateModal = true
            }
        } catch {
            // Silently ignore offline / missing-release errors during background startup check.
        }
    }

    func checkForUpdatesManually() {
        isShowingUpdateModal = true
        status = .checking

        Task { @MainActor in
            do {
                let result = try await AppUpdateService.checkForUpdates()
                if result.hasUpdate {
                    availableUpdate = result
                    status = .available(result)
                } else {
                    availableUpdate = nil
                    status = .upToDate(currentVersion: result.currentVersion)
                }
            } catch {
                status = .error(
                    message: error.localizedDescription,
                    update: availableUpdate,
                    downloadedDMGURL: nil
                )
            }
        }
    }

    func startUpdate() {
        let targetUpdate: UpdateCheckResult?
        switch status {
        case .available(let update):
            targetUpdate = update
        case .error(_, let update, _):
            targetUpdate = update ?? availableUpdate
        default:
            targetUpdate = availableUpdate
        }

        guard let update = targetUpdate else { return }
        guard let downloadURL = update.downloadURL, let fileName = update.fileName else {
            status = .error(
                message: AppUpdateError.missingAsset.localizedDescription,
                update: update,
                downloadedDMGURL: nil
            )
            return
        }

        let initialProgress = UpdateDownloadProgress(percent: 0, downloaded: 0, total: update.fileSize ?? 0)
        status = .downloading(update, initialProgress)

        Task { @MainActor in
            var downloadedURL: URL?
            do {
                let dmgURL = try await AppUpdateService.downloadUpdate(
                    from: downloadURL,
                    fileName: fileName
                ) { progress in
                    Task { @MainActor in
                        if case .downloading(let current, _) = self.status {
                            self.status = .downloading(current, progress)
                        }
                    }
                }
                downloadedURL = dmgURL
                status = .installing(update)

                try await Task.detached(priority: .userInitiated) {
                    try AppUpdateService.installUpdateAndRelaunch(dmgURL: dmgURL)
                }.value
            } catch {
                status = .error(
                    message: error.localizedDescription,
                    update: update,
                    downloadedDMGURL: downloadedURL
                )
            }
        }
    }

    func openDownloadedDMG(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func openReleasesPage() {
        let urlString = availableUpdate?.releaseURL ?? AppUpdateService.releasesPageURL
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    var isBusy: Bool {
        switch status {
        case .downloading, .installing:
            return true
        default:
            return false
        }
    }
}
