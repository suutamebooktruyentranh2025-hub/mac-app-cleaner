import SwiftUI
import AppKit

/// Vai trò ngữ nghĩa của nút thao tác nhanh trên từng dòng danh sách.
enum RowActionRole: Sendable {
    case neutral
    case destructive
}

/// ButtonStyle tùy chỉnh cho nút thao tác dòng: phản hồi nhấn nhẹ mượt mà, không viền mặc định.
private struct RowActionButtonStyle: ButtonStyle {
    let isDisabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && !isDisabled
        configuration.label
            .scaleEffect(pressed ? 0.92 : 1.0)
            .opacity(pressed ? 0.85 : 1.0)
            .animation(.easeOut(duration: 0.14), value: pressed)
    }
}

/// Nút thao tác gọn gàng dạng Soft-Tint Pill (26×26 mặc định) cho hành động Mở Finder / Xóa.
struct RowActionButton: View {
    let systemName: String
    let role: RowActionRole
    let helpText: String
    var size: CGFloat = 26
    var iconSize: CGFloat? = nil
    var isOnSelectedRow: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appearsActive) private var appearsActive

    @State private var isHovered = false
    @State private var hasPushedCursor = false

    private var cornerRadius: CGFloat {
        size <= 24 ? 6.5 : 7.5
    }

    private var resolvedIconSize: CGFloat {
        if let iconSize { return iconSize }
        let base: CGFloat = role == .destructive ? 11.5 : 11.0
        return size <= 24 ? base - 0.5 : base
    }

    private var useActiveSelectionPalette: Bool {
        isOnSelectedRow && appearsActive
    }

    private var effectiveHovered: Bool {
        isHovered && !isDisabled
    }

    private var fillColor: Color {
        if isDisabled {
            return useActiveSelectionPalette
                ? Color.white.opacity(0.08)
                : Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.04)
        }
        if useActiveSelectionPalette {
            switch role {
            case .neutral:
                return Color.white.opacity(effectiveHovered ? 0.30 : 0.17)
            case .destructive:
                return Color(red: 1.0, green: 0.27, blue: 0.27)
                    .opacity(effectiveHovered ? 0.92 : 0.72)
            }
        }
        switch role {
        case .neutral:
            if effectiveHovered {
                return Color.accentColor.opacity(colorScheme == .dark ? 0.22 : 0.13)
            }
            return colorScheme == .dark
                ? Color.white.opacity(0.08)
                : Color.primary.opacity(0.055)
        case .destructive:
            if effectiveHovered {
                return Color.red.opacity(colorScheme == .dark ? 0.26 : 0.18)
            }
            return Color.red.opacity(colorScheme == .dark ? 0.14 : 0.085)
        }
    }

    private var borderColor: Color {
        if isDisabled {
            return useActiveSelectionPalette
                ? Color.white.opacity(0.14)
                : Color.primary.opacity(0.08)
        }
        if useActiveSelectionPalette {
            switch role {
            case .neutral:
                return Color.white.opacity(effectiveHovered ? 0.48 : 0.28)
            case .destructive:
                return Color.white.opacity(effectiveHovered ? 0.55 : 0.34)
            }
        }
        switch role {
        case .neutral:
            if effectiveHovered {
                return Color.accentColor.opacity(colorScheme == .dark ? 0.45 : 0.34)
            }
            return colorScheme == .dark
                ? Color.white.opacity(0.13)
                : Color.primary.opacity(0.11)
        case .destructive:
            if effectiveHovered {
                return Color.red.opacity(colorScheme == .dark ? 0.52 : 0.42)
            }
            return Color.red.opacity(colorScheme == .dark ? 0.28 : 0.20)
        }
    }

    private var foregroundColor: Color {
        if isDisabled {
            return useActiveSelectionPalette
                ? Color.white.opacity(0.38)
                : Color.secondary.opacity(0.45)
        }
        if useActiveSelectionPalette {
            return .white
        }
        switch role {
        case .neutral:
            if effectiveHovered {
                return Color.accentColor
            }
            return colorScheme == .dark
                ? Color.primary.opacity(0.78)
                : Color.primary.opacity(0.68)
        case .destructive:
            if colorScheme == .dark {
                return effectiveHovered
                    ? Color(red: 1.0, green: 0.48, blue: 0.45)
                    : Color(red: 1.0, green: 0.40, blue: 0.38)
            }
            return Color.red.opacity(effectiveHovered ? 1.0 : 0.88)
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let buttonRole: ButtonRole? = role == .destructive ? .destructive : nil

        Button(role: buttonRole, action: action) {
            Image(systemName: systemName)
                .font(.system(size: resolvedIconSize, weight: .semibold))
                .foregroundStyle(foregroundColor)
                .frame(width: size, height: size)
                .background(fillColor, in: shape)
                .overlay(
                    shape.strokeBorder(borderColor, lineWidth: 0.75)
                )
                .contentShape(shape)
        }
        .buttonStyle(RowActionButtonStyle(isDisabled: isDisabled))
        .disabled(isDisabled)
        .overlay {
            if isDisabled {
                Color.clear
                    .contentShape(shape)
                    .help(helpText)
            }
        }
        .help(helpText)
        .accessibilityLabel(helpText)
        .animation(.easeOut(duration: 0.14), value: effectiveHovered)
        .onHover { hovering in
            isHovered = hovering
            setPointerCursor(hovering)
        }
        .onChange(of: isDisabled) { _, disabled in
            if disabled {
                isHovered = false
                setPointerCursor(false)
            }
        }
        .onChange(of: appearsActive) { _, active in
            if !active {
                isHovered = false
                setPointerCursor(false)
            }
        }
        .onDisappear {
            isHovered = false
            setPointerCursor(false)
        }
    }

    private func setPointerCursor(_ active: Bool) {
        if active && !isDisabled {
            if !hasPushedCursor {
                NSCursor.pointingHand.push()
                hasPushedCursor = true
            }
        } else if hasPushedCursor {
            NSCursor.pop()
            hasPushedCursor = false
        }
    }
}

/// Nhóm 2 nút thao tác tiêu chuẩn (Mở trong Finder + Chuyển vào Thùng Rác) với khoảng cách và kích thước đồng bộ.
struct RowActionGroup: View {
    let onOpenInFinder: () -> Void
    var onTrash: (() -> Void)? = nil
    var isTrashDisabled: Bool = false
    var showTrash: Bool = true
    var isOnSelectedRow: Bool = false
    var buttonSize: CGFloat = 26
    var finderHelpText: String = "Mở trong Finder"
    var trashHelpText: String = "Chuyển vào Thùng Rác"
    var protectedTrashHelpText: String = "Mục hệ thống được bảo vệ — không thể xóa"

    var body: some View {
        HStack(spacing: 6) {
            RowActionButton(
                systemName: "arrow.up.forward",
                role: .neutral,
                helpText: finderHelpText,
                size: buttonSize,
                isOnSelectedRow: isOnSelectedRow,
                action: onOpenInFinder
            )

            if showTrash, let onTrash {
                RowActionButton(
                    systemName: "trash",
                    role: .destructive,
                    helpText: isTrashDisabled ? protectedTrashHelpText : trashHelpText,
                    size: buttonSize,
                    isOnSelectedRow: isOnSelectedRow,
                    isDisabled: isTrashDisabled,
                    action: onTrash
                )
            }
        }
    }
}
