import SwiftUI

/// Opens the photo or video editor. Android equivalent: `MediaEditorDialog`.
struct MediaEditor: View {
    let item: MediaItem
    /// A copy also goes into this album.
    var album: MediaAlbum? = nil
    /// Gets the word to show: "Saved" or "Updated".
    let onSaved: (String) -> Void

    var body: some View {
        Group {
            if item.isVideo {
                VideoEditorView(item: item, album: album, onSaved: onSaved)
            } else {
                PhotoEditorView(item: item, album: album, onSaved: onSaved)
            }
        }
        .foregroundStyle(Palette.softWhite)
        .background(Palette.stage)
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
    }
}

/// Close, Reset, Undo, Save copy and Save.
struct EditorTopBar: View {
    let hasChanges: Bool
    let isBusy: Bool
    /// Nil hides Undo.
    var canUndo: Bool? = nil
    let onClose: () -> Void
    let onReset: () -> Void
    var onUndo: () -> Void = {}
    let onSaveCopy: () -> Void
    let onSave: () -> Void

    private var isActive: Bool { hasChanges && !isBusy }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onClose) { Image(systemName: "xmark").scaledFont(17, weight: .semibold).frame(width: 48, height: 48).contentShape(Rectangle()) }
                .disabled(isBusy)
                .accessibilityLabel("Close editor")
            Button("Reset", action: onReset)
                .foregroundStyle(isActive ? Palette.softWhite : Palette.muted.opacity(0.5))
                .frame(minHeight: 48)
                .padding(.horizontal, 8)
                .disabled(!isActive)
            if let canUndo {
                Button(action: onUndo) { Image(systemName: "arrow.uturn.backward").scaledFont(17, weight: .medium).frame(width: 48, height: 48).contentShape(Rectangle()) }
                    .foregroundStyle(canUndo && !isBusy ? Palette.softWhite : Palette.muted.opacity(0.4))
                    .disabled(!canUndo || isBusy)
                    .accessibilityLabel("Undo last change")
            }
            Spacer(minLength: 0)
            Button("Save copy", action: onSaveCopy)
                .foregroundStyle(isActive ? Palette.softWhite : Palette.muted.opacity(0.5))
                .frame(minHeight: 48)
                .padding(.horizontal, 10)
                .disabled(!isActive)
                .accessibilityIdentifier("editor-save-copy")
            Button(action: onSave) {
                Text("Save")
                    .fontWeight(.semibold)
                    .foregroundStyle(isActive ? Palette.onLime : Palette.muted.opacity(0.6))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(isActive ? Palette.lime : Palette.panelRaised, in: Capsule())
                    .frame(minHeight: 48)
            }
            .disabled(!isActive)
            .padding(.trailing, 10)
            .accessibilityIdentifier("editor-save")
        }
        .scaledFont(14)
        .lineLimit(1)
        .buttonStyle(.plain)
        .frame(minHeight: 56)
    }
}

/// Text tabs with a short lime line under the open one.
struct EditorTabs<Tab: Hashable & RawRepresentable>: View where Tab.RawValue == String {
    let tabs: [Tab]
    @Binding var selected: Tab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                let isSelected = tab == selected
                Button { selected = tab } label: {
                    VStack(spacing: 5) {
                        Text(tab.rawValue)
                            .scaledFont(13, weight: isSelected ? .semibold : .medium)
                            .foregroundStyle(isSelected ? Palette.softWhite : Palette.muted.opacity(0.7))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Capsule().fill(isSelected ? Palette.lime : .clear).frame(width: 16, height: 2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("editor-\(tab.rawValue.lowercased())")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

/// A slider that resets with a double tap.
struct EditorSlider: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let valueText: String
    let onChange: (Double) -> Void
    let onEnd: () -> Void
    let onReset: () -> Void

    var body: some View {
        Slider(value: Binding(get: { value }, set: onChange), in: range) { isMoving in if !isMoving { onEnd() } }
            .tint(Palette.softWhite.opacity(0.85))
            .frame(minHeight: 48)
            .simultaneousGesture(TapGesture(count: 2).onEnded(onReset))
            .accessibilityLabel(title)
            .accessibilityValue(valueText)
    }
}

/// A round tool with its name. A lime dot marks one that changes the picture.
struct EditorToolButton: View {
    let icon: String
    let title: String
    var isSelected = false
    var isMarked = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(isSelected ? Palette.ink : Palette.softWhite)
                    .frame(width: 48, height: 48)
                    .background(isSelected ? Palette.softWhite : Palette.panelRaised, in: Circle())
                    .overlay(alignment: .topTrailing) {
                        if isMarked { Circle().fill(Palette.lime).frame(width: 9, height: 9).overlay { Circle().strokeBorder(Palette.panel, lineWidth: 1.5) } }
                    }
                Text(title).scaledFont(10).foregroundStyle(isSelected ? Palette.softWhite : Palette.muted).lineLimit(1)
            }
            .frame(minWidth: 64)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct EditorChip: View {
    let title: String
    var icon: String? = nil
    var isSelected = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .scaledFont(12, weight: .medium)
            .foregroundStyle(isSelected ? Palette.ink : Palette.softWhite)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? Palette.softWhite : Palette.panelRaised, in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Shows the original for as long as it is held.
struct HoldToCompare: View {
    let isEnabled: Bool
    @Binding var isComparing: Bool
    @GestureState private var isHeld = false

    var body: some View {
        Text("Hold to compare")
            .scaledFont(12)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Palette.panel, in: Capsule())
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.4)
            .gesture(DragGesture(minimumDistance: 0).updating($isHeld) { _, state, _ in state = true })
            .onChange(of: isHeld) { isComparing = isHeld && isEnabled }
            .allowsHitTesting(isEnabled)
            .accessibilityLabel("Compare with the original")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { isComparing.toggle() }
    }
}

extension View {
    /// Asks how to save, and before throwing changes away.
    func editorQuestions(
        asksToSave: Binding<Bool>, asksToDiscard: Binding<Bool>, item: MediaItem,
        onSave: @escaping (EditSaveMode) -> Void, onDiscard: @escaping () -> Void
    ) -> some View {
        let canReplace = EditSaver.canReplace(item)
        return confirmationDialog("Save your edit", isPresented: asksToSave, titleVisibility: .visible) {
            if canReplace { Button("Replace original") { onSave(.replace) } }
            Button("Save a copy") { onSave(.copy) }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text(canReplace ? "If you replace it, iOS keeps the original. To get it back, open Apple Photos and choose Revert."
                 : item.isLivePhoto ? "The edited copy is a still photo. Your Live Photo stays as it is."
                 : "This item can't be changed, but you can keep an edited copy.")
        }
        .confirmationDialog("Discard edits?", isPresented: asksToDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive, action: onDiscard)
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("Your changes haven't been saved. The original stays as it is.")
        }
    }
}

enum EditorText {
    /// "+12", "−5°" or "0"
    static func signed(_ value: Int, _ unit: String = "") -> String {
        value > 0 ? "+\(value)\(unit)" : value < 0 ? "−\(-value)\(unit)" : "0\(unit)"
    }
}
