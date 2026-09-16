import SwiftUI
import AppKit
import MacAppCleanerKit

private struct HorizontalBarShape: Shape {
    let ratio: Double

    func path(in rect: CGRect) -> Path {
        let clamped = min(1.0, max(0.0, ratio))
        let fillWidth = max(4, rect.width * clamped)
        return Path(
            roundedRect: CGRect(x: 0, y: 0, width: fillWidth, height: rect.height),
            cornerRadius: rect.height / 2
        )
    }
}

struct DiskItemRowView: View {
    let item: DiskItem
    let maxFolderSize: Int64
    let isSelected: Bool
    var onTrash: (() -> Void)? = nil
    @Environment(\.appearsActive) private var appearsActive
    @State private var isHovered = false

    private var relativeRatio: Double {
        guard !item.isCalculatingSize, maxFolderSize > 0 else { return 0 }
        return min(1.0, Double(item.size) / Double(maxFolderSize))
    }

    private var barGradient: LinearGradient {
        if item.isCalculatingSize {
            return LinearGradient(colors: [.secondary.opacity(0.35), .secondary.opacity(0.15)], startPoint: .leading, endPoint: .trailing)
        } else if item.isProtected {
            return LinearGradient(colors: [.purple, .indigo], startPoint: .leading, endPoint: .trailing)
        } else if relativeRatio > 0.6 {
            return LinearGradient(colors: [.orange, .red], startPoint: .leading, endPoint: .trailing)
        } else if relativeRatio > 0.25 {
            return LinearGradient(colors: [.blue, .cyan], startPoint: .leading, endPoint: .trailing)
        } else {
            return LinearGradient(colors: [.cyan, .mint], startPoint: .leading, endPoint: .trailing)
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            // Fast UTType/folder-cached icon (zero per-row IconServices IPC during scroll)
            AppIconView(
                url: item.url,
                size: 26,
                fallbackSystemName: item.isDirectory ? "folder.fill" : "doc.fill",
                showShadow: false,
                isDirectory: item.isDirectory
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if item.isProtected {
                        Image(systemName: "shield.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.purple)
                            .help("Tệp hệ thống được bảo vệ — Không cho phép xoá")
                    }

                    if item.isHidden {
                        Text("Ẩn")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.18))
                            .foregroundStyle(.secondary)
                            .clipShape(Capsule())
                    }
                }

                // Zero-GeometryReader relative size bar for 120Hz smooth scrolling
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(isSelected ? 0.22 : 0.10))

                    HorizontalBarShape(ratio: item.isCalculatingSize ? 0.12 : relativeRatio)
                        .fill(barGradient)
                }
                .frame(height: 4)
            }

            Spacer(minLength: 8)

            if isHovered {
                RowActionGroup(
                    onOpenInFinder: {
                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                    },
                    onTrash: onTrash,
                    isTrashDisabled: item.isProtected,
                    showTrash: !item.isProtected && onTrash != nil,
                    isOnSelectedRow: isSelected
                )
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }

            if item.isCalculatingSize {
                HStack(spacing: 4) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Đang tính...")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: true, vertical: false)
            } else {
                Text(ByteCountFormatter.format(bytes: item.size))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if item.isDirectory {
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(!isSelected && isHovered ? Color.primary.opacity(0.05) : Color.clear)
        )
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
        .onChange(of: appearsActive) { _, active in
            if !active {
                isHovered = false
            }
        }
    }
}
