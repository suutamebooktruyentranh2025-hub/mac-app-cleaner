import SwiftUI
import MacAppCleanerKit

struct UpdateModalView: View {
    @Bindable var viewModel: AppUpdateViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            headerView

            contentView

            footerView
        }
        .padding(22)
        .frame(width: 480)
        .interactiveDismissDisabled(viewModel.isBusy)
    }

    private var headerView: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: headerColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 48, height: 48)

                Image(systemName: headerIcon)
                    .font(.system(size: 22))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(headerTitle)
                    .font(.headline)
                Text(headerSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var contentView: some View {
        switch viewModel.status {
        case .idle, .checking:
            HStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                Text("Đang kiểm tra bản phát hành mới nhất từ GitHub Releases...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(14)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

        case .upToDate(let currentVersion):
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bạn đang sử dụng phiên bản mới nhất")
                        .font(.subheadline.bold())
                    Text("Phiên bản hiện tại: v\(currentVersion)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(14)
            .background(Color.green.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

        case .available(let update):
            updateDetailsCard(update)

        case .downloading(let update, let progress):
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Đang tải v\(update.remoteVersion)...")
                        .font(.subheadline.bold())
                    Spacer()
                    Text("\(Int(progress.percent.rounded()))%")
                        .font(.caption.monospacedDigit().bold())
                        .foregroundStyle(Color.accentColor)
                }

                ProgressView(value: progress.percent, total: 100)
                    .progressViewStyle(.linear)

                HStack {
                    Text(update.fileName ?? "MacAppCleaner.dmg")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(formatBytes(progress.downloaded)) / \(formatBytes(max(progress.total, update.fileSize ?? 0)))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

        case .installing(let update):
            HStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Đang cài đặt v\(update.remoteVersion)...")
                        .font(.subheadline.bold())
                    Text("Ứng dụng sẽ tự động thay thế và khởi động lại ngay sau khi hoàn tất.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(14)
            .background(Color.accentColor.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

        case .error(let message, _, _):
            VStack(alignment: .leading, spacing: 8) {
                Label("Cập nhật không thành công", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.orange.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func updateDetailsCard(_ update: UpdateCheckResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("v\(update.currentVersion)")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.14))
                    .clipShape(Capsule())

                Image(systemName: "arrow.right")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)

                Text("v\(update.remoteVersion)")
                    .font(.caption.monospacedDigit().bold())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(Capsule())

                Spacer()

                if let size = update.fileSize, size > 0 {
                    Text(formatBytes(size))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if !update.releaseDate.isEmpty {
                Text("Phát hành: \(formattedReleaseDate(update.releaseDate))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if !update.changelog.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Divider()
                Text("Nội dung thay đổi")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)

                ScrollView {
                    Text(update.changelog)
                        .font(.caption)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 150)
                .padding(8)
                .background(Color(NSColor.textBackgroundColor).opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(14)
        .background(Color.secondary.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var footerView: some View {
        HStack(spacing: 10) {
            switch viewModel.status {
            case .idle, .checking:
                Spacer()
                Button("Đóng") { dismiss() }
                    .buttonStyle(.bordered)

            case .upToDate:
                Button {
                    viewModel.checkForUpdatesManually()
                } label: {
                    Label("Kiểm tra lại", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Đóng") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)

            case .available:
                Button("Mở GitHub") {
                    viewModel.openReleasesPage()
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)

                Spacer()

                Button("Để sau") { dismiss() }
                    .buttonStyle(.bordered)

                Button {
                    viewModel.startUpdate()
                } label: {
                    Label("Cập nhật ngay", systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)

            case .downloading, .installing:
                Spacer()
                Text("Vui lòng không đóng ứng dụng trong khi cập nhật...")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()

            case .error(_, let update, let dmgURL):
                Button("Mở GitHub Releases") {
                    viewModel.openReleasesPage()
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)

                Spacer()

                if let dmgURL {
                    Button("Mở DMG thủ công") {
                        viewModel.openDownloadedDMG(dmgURL)
                    }
                    .buttonStyle(.bordered)
                }

                if update != nil {
                    Button("Thử lại") {
                        viewModel.startUpdate()
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("Thử lại") {
                        viewModel.checkForUpdatesManually()
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button("Đóng") { dismiss() }
                    .buttonStyle(.bordered)
            }
        }
    }

    private var headerTitle: String {
        switch viewModel.status {
        case .idle, .checking:
            return "Kiểm tra cập nhật"
        case .upToDate:
            return "Đã là phiên bản mới nhất"
        case .available(let update):
            return "Đã có phiên bản mới v\(update.remoteVersion)"
        case .downloading:
            return "Đang tải bản cập nhật"
        case .installing:
            return "Đang cài đặt bản cập nhật"
        case .error:
            return "Lỗi cập nhật"
        }
    }

    private var headerSubtitle: String {
        switch viewModel.status {
        case .available:
            return "MacAppCleaner sẽ tự động tải, thay thế trong /Applications và khởi động lại."
        case .downloading, .installing:
            return "Quá trình cập nhật diễn ra trực tiếp qua GitHub Releases."
        default:
            return "Cập nhật tự động từ GitHub Releases chính thức."
        }
    }

    private var headerIcon: String {
        switch viewModel.status {
        case .upToDate:
            return "checkmark.seal.fill"
        case .error:
            return "exclamationmark.triangle.fill"
        default:
            return "arrow.down.circle.fill"
        }
    }

    private var headerColors: [Color] {
        switch viewModel.status {
        case .upToDate:
            return [Color.green.opacity(0.85), Color.teal]
        case .error:
            return [Color.orange.opacity(0.85), Color.red.opacity(0.85)]
        default:
            return [Color.blue.opacity(0.85), Color.indigo]
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(bytes, 0), countStyle: .file)
    }

    private func formattedReleaseDate(_ isoString: String) -> String {
        let iso = ISO8601DateFormatter()
        guard let date = iso.date(from: isoString) else {
            return isoString
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.locale = Locale(identifier: "vi_VN")
        return formatter.string(from: date)
    }
}
