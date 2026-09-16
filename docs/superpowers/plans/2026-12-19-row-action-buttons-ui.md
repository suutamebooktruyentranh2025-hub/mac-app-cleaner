# Row Action Buttons UI Redesign — Implementation Plan

### Task 57: Create `RowActionButton.swift`
- [ ] Implement `RowActionRole` (`.neutral`, `.destructive`), `RowActionButton`, and `RowActionGroup` in `Sources/MacAppCleaner/Views/Components/RowActionButton.swift` with uniform `26×26` soft-tint rounded containers, press scale feedback, selected-row contrast adaptation, disabled styling, and leak-free `NSCursor.pointingHand` handling (`onHover` + `onDisappear` balance).

### Task 58: Integrate Across Views
- [ ] Update `DiskItemRowView.swift` to use `RowActionGroup` (Finder + Trash) with smooth fade/scale appearance on hover and zero layout height jump.
- [ ] Update `QuickFilterView.swift` to use `RowActionGroup` (Finder + Trash, respecting `item.isProtected` disabled state).
- [ ] Update `DiskHierarchyView.swift` breadcrumb Finder button and `AppDetailView.swift` Finder buttons to use `RowActionButton`.

### Task 59: Review, Auto-Fix & Final Verification
- [ ] Inspect `git diff` across all modified/new UI files (cursor balance, Light/Dark & selected-row contrast, hit target sizing, Swift 6 concurrency).
- [ ] Fix any Critical/Important findings.
- [ ] Run `swift test && swift build && git status -sb` and update `docs/plans/task.md`.
