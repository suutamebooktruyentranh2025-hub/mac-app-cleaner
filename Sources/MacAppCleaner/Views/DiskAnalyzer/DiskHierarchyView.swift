import SwiftUI
import AppKit
import MacAppCleanerKit

struct DiskHierarchyView: View {
    @Bindable var viewModel: DiskAnalyzerViewModel

    var body: some View {
        VStack(spacing: 0) {
            // Search and Controls Header
            VStack(spacing: 8) {
                // Top Row: Search Field + Scope Menu + Hidden Toggle + Back + Refresh
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 13))

                        TextField("Tìm kiếm tệp hoặc thư mục...", text: $viewModel.searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))

                        if !viewModel.searchText.isEmpty {
                            Button(action: { viewModel.searchText = "" }) {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    )

                    // Scan Scope Menu (User Home vs System Root)
                    Menu {
                        ForEach(DiskAnalyzerViewModel.ScanScope.allCases) { scope in
                            Button {
                                viewModel.setScope(scope)
                                Task {
                                    if viewModel.filterMode == .hierarchy {
                                        await viewModel.scan(scope: scope, force: false)
                                    } else {
                                        await viewModel.ensureLargeFilesScanned(force: false)
                                    }
                                }
                            } label: {
                                if viewModel.scanScope == scope {
                                    Label(scope.rawValue, systemImage: "checkmark")
                                } else {
                                    Label(scope.rawValue, systemImage: scope.icon)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: viewModel.scanScope.icon)
                                .foregroundStyle(.blue)
                            Text(viewModel.scanScope.rawValue)
                                .font(.system(size: 12, weight: .medium))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    // Toggle Hidden Files (Available across all modes with ⌘⇧. shortcut)
                    Button(action: {
                        Task {
                            await viewModel.toggleHiddenFiles()
                        }
                    }) {
                        HStack(spacing: 5) {
                            if viewModel.isScanningHierarchy {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: viewModel.showHiddenFiles ? "eye.fill" : "eye.slash")
                                    .font(.system(size: 11))
                            }
                            Text(viewModel.showHiddenFiles ? "Tệp ẩn: Bật" : "Tệp ẩn: Tắt")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, 2)
                        .foregroundStyle(viewModel.showHiddenFiles ? Color.blue : Color.secondary)
                    }
                    .buttonStyle(.bordered)
                    .tint(viewModel.showHiddenFiles ? Color.blue : nil)
                    .controlSize(.small)
                    .help(viewModel.showHiddenFiles ? "Đang hiển thị tệp và thư mục ẩn (Nhấn hoặc dùng phím ⌘⇧. để tắt)" : "Đang ẩn tệp và thư mục ẩn (Nhấn hoặc dùng phím ⌘⇧. để bật)")
                    .keyboardShortcut(".", modifiers: [.command, .shift])

                    if !viewModel.navigationHistory.isEmpty && viewModel.filterMode == .hierarchy {
                        Button(action: {
                            Task {
                                await viewModel.navigateBack()
                            }
                        }) {
                            Label("Trở lại", systemImage: "chevron.left")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.upArrow, modifiers: .command)
                        .help("Quay lại thư mục trước (⌘↑)")
                    }

                    Button(action: {
                        Task {
                            if viewModel.filterMode == .hierarchy {
                                await viewModel.refreshCurrentDirectory()
                            } else {
                                await viewModel.ensureLargeFilesScanned(force: true)
                            }
                        }
                    }) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.isScanning)
                    .help(
                        viewModel.isScanning
                        ? "Đang trong quá trình quét..."
                        : (viewModel.navigationHistory.isEmpty ? "Quét lại toàn bộ thư mục gốc" : "Quét lại thư mục hiện tại")
                    )
                }

                // Second Row: Mode Segmented Picker
                HStack {
                    Picker("Chế độ xem", selection: $viewModel.filterMode) {
                        ForEach(DiskAnalyzerViewModel.FilterMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 360)

                    Spacer()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Disk Storage Capacity Overview Card
            DiskStorageOverviewCard(
                storageInfo: viewModel.diskStorageInfo,
                scope: viewModel.scanScope
            )
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 6)

            Group {
                if viewModel.filterMode == .hierarchy {
                    hierarchyContentView
                } else {
                    QuickFilterView(viewModel: viewModel)
                }
            }
            .task(id: viewModel.filterMode) {
                if viewModel.filterMode != .hierarchy {
                    await viewModel.ensureLargeFilesScanned(force: false)
                }
            }
        }
        .alert(
            "Chuyển vào Thùng Rác?",
            isPresented: Binding(
                get: { viewModel.itemPendingTrash != nil },
                set: { if !$0 { viewModel.itemPendingTrash = nil } }
            ),
            presenting: viewModel.itemPendingTrash
        ) { item in
            Button("Hủy bỏ", role: .cancel) {
                viewModel.itemPendingTrash = nil
            }
            Button("Chuyển vào Thùng Rác", role: .destructive) {
                let target = item
                viewModel.itemPendingTrash = nil
                Task {
                    await viewModel.trashItem(target)
                }
            }
        } message: { item in
            Text("'\(item.name)' (\(ByteCountFormatter.format(bytes: item.size))) sẽ được chuyển an toàn vào Thùng Rác của macOS. Bạn có thể khôi phục bằng 'Put Back' bất cứ lúc nào.")
        }
        .alert("Thông báo lỗi", isPresented: $viewModel.showErrorAlert) {
            Button("Đã hiểu", role: .cancel) {
                viewModel.showErrorAlert = false
            }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var hierarchyContentView: some View {
        if viewModel.isScanningHierarchy && viewModel.currentRoot == nil {
            VStack(spacing: 12) {
                Spacer()
                ProgressView()
                    .scaleEffect(1.1)
                Text("Đang phân tích cấu trúc & tính dung lượng thư mục...")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let root = viewModel.currentRoot {
            let items = viewModel.displayedChildren
            let maxSize = items.first(where: { !$0.isCalculatingSize })?.size ?? 1

            VStack(alignment: .leading, spacing: 0) {
                breadcrumbBar(root: root)

                Divider()

                if viewModel.isScanningHierarchy && viewModel.scanTotalCount > 0 {
                    VStack(spacing: 4) {
                        ProgressView(
                            value: Double(min(viewModel.scanCompletedCount, viewModel.scanTotalCount)),
                            total: Double(max(1, viewModel.scanTotalCount))
                        )
                        .progressViewStyle(.linear)
                        .controlSize(.mini)

                        HStack {
                            Text("Đang tính dung lượng: \(viewModel.scanCompletedCount)/\(viewModel.scanTotalCount) thư mục • Danh sách giữ ổn định và sẽ tự sắp xếp khi hoàn tất")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.accentColor.opacity(0.05))

                    Divider()
                }

                if items.isEmpty && !viewModel.searchText.isEmpty {
                    VStack(spacing: 12) {
                        Spacer()
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 36))
                            .foregroundStyle(.secondary.opacity(0.6))
                        Text("Không tìm thấy tệp hoặc thư mục khớp với \"\(viewModel.searchText)\"")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                        Button("Xóa tìm kiếm") {
                            viewModel.searchText = ""
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(selection: Binding(
                        get: { viewModel.selectedItem?.url.standardizedFileURL.path },
                        set: { newPath in
                            guard let newPath else {
                                viewModel.selectedItem = nil
                                return
                            }
                            if let match = items.first(where: { $0.url.standardizedFileURL.path == newPath }) {
                                viewModel.selectedItem = match
                            }
                        }
                    )) {
                        ForEach(items, id: \.url.standardizedFileURL.path) { child in
                            let childPath = child.url.standardizedFileURL.path
                            DiskItemRowView(
                                item: child,
                                maxFolderSize: maxSize,
                                isSelected: viewModel.selectedItem?.url.standardizedFileURL.path == childPath,
                                onTrash: child.isProtected ? nil : {
                                    viewModel.itemPendingTrash = child
                                }
                            )
                            .tag(childPath)
                            .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
                            .contentShape(Rectangle())
                            .simultaneousGesture(
                                TapGesture(count: 2).onEnded {
                                    if child.isDirectory {
                                        Task {
                                            await viewModel.navigateInto(item: child)
                                        }
                                    }
                                }
                            )
                            .contextMenu {
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([child.url])
                                } label: {
                                    Label("Mở trong Finder", systemImage: "folder")
                                }

                                if child.isDirectory {
                                    Button {
                                        Task {
                                            await viewModel.navigateInto(item: child)
                                        }
                                    } label: {
                                        Label("Mở thư mục", systemImage: "arrow.right.circle")
                                    }
                                }

                                Divider()

                                Button(role: .destructive) {
                                    viewModel.itemPendingTrash = child
                                } label: {
                                    Label("Chuyển vào Thùng Rác", systemImage: "trash")
                                }
                                .disabled(child.isProtected)
                            }
                        }
                    }
                    .listStyle(.inset)
                    .onKeyPress(.return) {
                        if let selected = viewModel.selectedItem, selected.isDirectory {
                            Task {
                                await viewModel.navigateInto(item: selected)
                            }
                            return .handled
                        }
                        return .ignored
                    }
                }

                // Bottom status bar
                Divider()
                HStack(spacing: 8) {
                    if viewModel.isScanningHierarchy {
                        ProgressView()
                            .controlSize(.mini)
                        Text(viewModel.statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if !viewModel.searchText.isEmpty {
                        Text("Tìm thấy \(items.count) / \(root.children?.count ?? 0) mục")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(root.children?.count ?? 0) mục trong thư mục này")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if viewModel.isPrewarmingCache && !viewModel.isScanningHierarchy {
                        HStack(spacing: 4) {
                            ProgressView()
                                .controlSize(.mini)
                            Text("Đang lập chỉ mục cache nền...")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    } else if let cachedDate = viewModel.lastCachedDate, !viewModel.isScanningHierarchy {
                        Text("• Cache: \(cachedDate.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    Spacer()
                    Text("Nhấn đúp hoặc Enter để mở thư mục • ⌘↑ để quay lại")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(nsColor: .windowBackgroundColor))
            }
        } else {
            VStack(spacing: 12) {
                Spacer()
                ProgressView()
                    .scaleEffect(1.1)
                Text("Đang khởi tạo quét dung lượng ổ đĩa...")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task {
                if viewModel.currentRoot == nil {
                    await viewModel.scanHomeDirectory()
                }
            }
        }
    }

    @ViewBuilder
    private func breadcrumbBar(root: DiskItem) -> some View {
        let crumbs = viewModel.breadcrumbs
        let rootPath = root.url.standardizedFileURL.path

        HStack(spacing: 8) {
            // Quick 1-step Back Button (always interactive even during progressive sizing)
            if !viewModel.navigationHistory.isEmpty {
                Button {
                    Task {
                        await viewModel.navigateBack()
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(5)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.primary.opacity(0.1), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .help("Quay lại thư mục trước (⌘↑)")
            }

            // Interactive Breadcrumb Trail (strictly unique by canonical path)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(crumbs.enumerated()), id: \.element.url.standardizedFileURL.path) { index, item in
                            let itemPath = item.url.standardizedFileURL.path
                            let isCurrent = (index == crumbs.count - 1)
                            let isFirst = (index == 0)

                            if !isFirst {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 1)
                            }

                            Button {
                                if !isCurrent {
                                    Task {
                                        await viewModel.navigateToBreadcrumb(item)
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    if isFirst {
                                        Image(systemName: viewModel.scanScope == .userHome ? "house.fill" : "internaldrive.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                                    } else {
                                        Image(systemName: isCurrent ? "folder.fill" : "folder")
                                            .font(.system(size: 11))
                                            .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
                                    }

                                    Text(item.name)
                                        .font(.system(size: 11, weight: isCurrent ? .semibold : .regular))
                                        .foregroundStyle(isCurrent ? Color.primary : .secondary)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(
                                    isCurrent
                                    ? Color.accentColor.opacity(0.12)
                                    : Color.clear
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(isCurrent)
                            .help(isCurrent ? "Thư mục hiện tại: \(item.url.path)" : "Nhấn để quay về '\(item.name)'")
                            .id(itemPath)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onChange(of: rootPath) { _, newPath in
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(newPath, anchor: .trailing)
                    }
                }
            }

            Spacer(minLength: 8)

            // Open in Finder
            RowActionButton(
                systemName: "arrow.up.forward",
                role: .neutral,
                helpText: "Mở thư mục này trong Finder",
                size: 24
            ) {
                NSWorkspace.shared.activateFileViewerSelecting([root.url])
            }

            Divider()
                .frame(height: 14)

            // Total Size
            HStack(spacing: 4) {
                if root.isCalculatingSize {
                    ProgressView()
                        .controlSize(.mini)
                }
                Text(ByteCountFormatter.format(bytes: root.size))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.accentColor)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.06))
    }
}
