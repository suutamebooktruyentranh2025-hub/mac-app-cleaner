# Row Action Buttons UI Redesign — Design Spec

**Date:** 2026-12-19  
**Scope:** Redesign the inline "Open in Finder" and "Move to Trash" row action buttons across `DiskItemRowView`, `QuickFilterView`, `DiskHierarchyView`, and `AppDetailView`.

---

## 1. Visual Critique of Current UI
- Both buttons are bare floating `11–12pt` outline SF Symbols (`arrow.up.right.square` and `trash`) with `.buttonStyle(.plain)`.
- No container surface, tiny click target, no hover highlight, no press feedback, no pointer cursor, and poor contrast against selected macOS `List` rows.

---

## 2. Evaluated Approaches
1. **A. Enlarged Bare Icons:** Larger glyphs without containers. *Rejected* — still lacks affordance and hover states.
2. **B. Reusable `RowActionButton` Soft-Tint Pill Component (Selected):**
   - Uniform `26×26` rounded-square (`cornerRadius: 7`, `.continuous`) hit targets aligned cleanly with row icon metrics (zero row-height jitter when appearing on hover).
   - Uses crisp `arrow.up.forward` (avoiding box-inside-box clutter) for Finder and `trash` (`11.5pt`, `.semibold`) for Trash.
   - **Soft-tint visual hierarchy:**
     - `.neutral` (Finder): subtle frosted fill (`Color.primary.opacity(0.06)`) + hairline border (`Color.primary.opacity(0.10)`) → transitions smoothly on hover to Soft Primary tint (`Color.accentColor.opacity(0.14)`, border `Color.accentColor.opacity(0.32)`, icon `Color.accentColor`).
     - `.destructive` (Trash): subtle soft red tint (`Color.red.opacity(0.10)`, border `Color.red.opacity(0.22)`, icon `Color.red`) → intensifies cleanly on hover (`Color.red.opacity(0.20)`, border `Color.red.opacity(0.42)`).
     - **Selected-row adaptive mode (`isOnSelectedRow: true`):** adapts cleanly to macOS native blue/gray selection highlight using crisp translucent frosted surface (`Color.white.opacity(0.16)` → `0.28` on hover) so contrast stays sharp.
     - **Disabled state:** muted `0.38` opacity with neutral border, no hover/press animation.
   - Custom `RowActionButtonStyle` with subtle `0.92` press scale and safe balanced `NSCursor.pointingHand` handling (with `onDisappear` cleanup to prevent stuck cursors!).
3. **C. Text-Labeled Pill Buttons (`Finder` / `Xóa`):** *Rejected* — crowds narrow split-pane rows.

---

## 3. Target Rollout
- New component: `Sources/MacAppCleaner/Views/Components/RowActionButton.swift`
- Integrated in:
  - `DiskItemRowView.swift` (hover actions)
  - `QuickFilterView.swift` (large/huge file row actions)
  - `DiskHierarchyView.swift` (breadcrumb bar Finder action)
  - `AppDetailView.swift` (app bundle & residual file Finder actions)
