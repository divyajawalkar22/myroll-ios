import SwiftUI

/// Auto, Crop, Adjust, Filters and Markup. Android equivalent: `PhotoEditorScreen`.
struct PhotoEditorView: View {
    enum Tab: String, CaseIterable {
        case auto = "Auto", crop = "Crop", adjust = "Adjust", filters = "Filters", markup = "Markup"
    }

    let album: MediaAlbum?
    let onSaved: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var model: PhotoEditorModel
    @State private var tab = Tab.auto
    @State private var ratio = CropRatio.free
    @State private var adjustment = PhotoAdjustment.brightness
    @State private var isHighlighter = false
    @State private var ink = MarkupInk.all[0].color
    @State private var isComparing = false
    @State private var asksToSave = false
    @State private var asksToDiscard = false

    init(item: MediaItem, album: MediaAlbum?, onSaved: @escaping (String) -> Void) {
        _model = State(initialValue: PhotoEditorModel(item: item))
        self.album = album
        self.onSaved = onSaved
    }

    var body: some View {
        VStack(spacing: 0) {
            EditorTopBar(
                hasChanges: model.history.hasChanges, isBusy: model.isSaving, canUndo: model.history.canUndo,
                onClose: { if model.history.hasChanges { asksToDiscard = true } else { dismiss() } },
                onReset: {
                    model.reset()
                    ratio = .free
                },
                onUndo: { model.undo() },
                onSaveCopy: { save(.copy) },
                onSave: { asksToSave = true }
            )
            stage.padding(.horizontal, 18).padding(.vertical, 10)
            messageRow
            panel
                .frame(maxWidth: .infinity, minHeight: 148)
                .opacity(model.original == nil ? 0.4 : 1)
                .disabled(model.original == nil || model.isSaving)
            EditorTabs(tabs: Tab.allCases, selected: $tab).disabled(model.isSaving)
        }
        .task { await model.open() }
        .onChange(of: tab) {
            model.endGesture()
            model.showsWholePhoto = tab == .crop
        }
        .editorQuestions(asksToSave: $asksToSave, asksToDiscard: $asksToDiscard, item: model.item, onSave: save) { dismiss() }
    }

    private func save(_ mode: EditSaveMode) {
        Task {
            guard await model.save(mode, album: album) else { return }
            onSaved(mode == .copy ? "Saved" : "Updated")
            dismiss()
        }
    }

    // MARK: Photo

    private var stage: some View {
        GeometryReader { geo in
            if let original = model.original, let preview = model.preview {
                let image = isComparing ? original : preview.image
                let bounds = EditFrame.fitted(CGSize(width: image.width, height: image.height), in: geo.size)
                ZStack(alignment: .topLeading) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .frame(width: bounds.width, height: bounds.height)
                        .offset(x: bounds.minX, y: bounds.minY)
                        .accessibilityElement()
                        .accessibilityLabel(isComparing ? "Original photo" : "Edited photo")
                        .accessibilityIdentifier("editor-photo")
                    if isComparing {
                        Text("Original")
                            .scaledFont(12)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Palette.ink.opacity(0.6), in: Capsule())
                            .frame(maxWidth: .infinity)
                            .padding(.top, 8)
                    } else if tab == .crop, !preview.includesCrop {
                        CropFrame(model: model, bounds: bounds, ratio: ratio.ratio(in: CGSize(width: image.width, height: image.height)))
                    } else if tab == .markup, preview.includesCrop {
                        DrawingArea(model: model, preview: preview, bounds: bounds, color: ink, isHighlighter: isHighlighter)
                    }
                }
            } else if model.original == nil, model.errorMessage != nil {
                Text("This photo can't be opened for editing.")
                    .scaledFont(13)
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().tint(Palette.lime).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var messageRow: some View {
        HStack(spacing: 8) {
            if model.isSaving {
                ProgressView().controlSize(.small).tint(Palette.lime)
                Text("Saving at full size. Your original stays safe.").foregroundStyle(Palette.muted)
            } else if let message = model.errorMessage {
                Text(message).foregroundStyle(Palette.error)
            }
            Spacer(minLength: 0)
            HoldToCompare(isEnabled: model.history.hasChanges && model.original != nil && !model.isSaving, isComparing: $isComparing)
        }
        .scaledFont(11)
        .lineLimit(3)
        .padding(.leading, 16)
        .padding(.trailing, 10)
    }

    // MARK: Tools

    @ViewBuilder
    private var panel: some View {
        switch tab {
        case .auto: autoPanel
        case .crop: cropPanel
        case .adjust: adjustPanel
        case .filters: filtersPanel
        case .markup: markupPanel
        }
    }

    private var autoPanel: some View {
        let isOn = model.edit.enhance != nil
        return VStack(spacing: 12) {
            Button { model.update { $0.enhance = isOn ? nil : model.enhancement } } label: {
                Label(isOn ? "Enhanced" : "Enhance", systemImage: "wand.and.stars")
                    .scaledFont(15, weight: .semibold)
                    .foregroundStyle(isOn ? Palette.onLime : Palette.softWhite)
                    .padding(.horizontal, 30)
                    .padding(.vertical, 14)
                    .background(isOn ? Palette.lime : Palette.panelRaised, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(model.enhancement == nil)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            Text("Balances light, contrast and colour in one tap.").scaledFont(11).foregroundStyle(Palette.muted)
        }
    }

    private var cropPanel: some View {
        VStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(CropRatio.allCases) { option in
                        EditorChip(title: option.rawValue, isSelected: option == ratio) { choose(option) }
                    }
                }
                .padding(.horizontal, 12)
            }
            HStack(spacing: 0) {
                iconButton("rotate.right", "Rotate 90 degrees") {
                    ratio = ratio.rotated
                    model.update { $0.rotateClockwise() }
                }
                let degrees = Int(model.edit.straighten.rounded())
                VStack(spacing: 0) {
                    Text(EditorText.signed(degrees, "°")).scaledFont(12).foregroundStyle(degrees == 0 ? Palette.muted : Palette.softWhite)
                    EditorSlider(title: "Straighten", value: model.edit.straighten, range: -45...45, valueText: "\(degrees) degrees",
                                 onChange: { value in model.preview { $0.straighten = value.rounded() } },
                                 onEnd: { model.endGesture() }, onReset: { model.update { $0.straighten = 0 } })
                }
                iconButton("arrow.left.and.right.righttriangle.left.righttriangle.right", "Flip horizontally") { model.update { $0.flip() } }
            }
            .padding(.horizontal, 6)
        }
    }

    private func choose(_ option: CropRatio) {
        ratio = option
        let size = model.sourceSize
        let frame = model.edit.quarterTurns % 2 == 0 ? size : CGSize(width: size.height, height: size.width)
        model.update { edit in
            switch option {
            case .free: break
            case .original: edit.crop = nil
            default: edit.crop = option.ratio(in: frame).map(CropBox.centered)
            }
        }
    }

    private func iconButton(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 20)).frame(width: 48, height: 48).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
    }

    private var adjustPanel: some View {
        let value = Int((model.edit[adjustment] * 100).rounded())
        return VStack(spacing: 0) {
            valueRow(adjustment.title, EditorText.signed(value))
            EditorSlider(title: adjustment.title, value: model.edit[adjustment] * 100, range: -100...100, valueText: EditorText.signed(value),
                         onChange: { next in model.preview { $0[adjustment] = next.rounded() / 100 } },
                         onEnd: { model.endGesture() }, onReset: { model.update { $0[adjustment] = 0 } })
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(PhotoAdjustment.allCases) { option in
                        EditorToolButton(icon: option.icon, title: option.title, isSelected: option == adjustment, isMarked: model.edit[option] != 0) {
                            adjustment = option
                        }
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Palette.muted)
            Spacer()
            Text(value).fontWeight(.semibold)
        }
        .scaledFont(12)
        .padding(.horizontal, 20)
        .accessibilityHidden(true)
    }

    private var filtersPanel: some View {
        let strength = Int((model.edit.filterStrength * 100).rounded())
        let isActive = model.edit.filter != .original
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                valueRow("Strength", "\(strength)")
                EditorSlider(title: "Filter strength", value: Double(strength), range: 0...100, valueText: "\(strength)",
                             onChange: { value in model.preview { $0.filterStrength = value.rounded() / 100 } },
                             onEnd: { model.endGesture() }, onReset: { model.update { $0.filterStrength = 1 } })
                    .padding(.horizontal, 20)
            }
            .disabled(!isActive)
            .opacity(isActive ? 1 : 0.4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(PhotoFilter.allCases) { filterButton($0) } }.padding(.horizontal, 12)
            }
        }
    }

    private func filterButton(_ filter: PhotoFilter) -> some View {
        let isSelected = model.edit.filter == filter
        return Button {
            model.update {
                if $0.filter != filter { $0.filterStrength = 1 }
                $0.filter = filter
            }
        } label: {
            VStack(spacing: 4) {
                Palette.panelRaised
                    .frame(width: 60, height: 60)
                    .overlay { if let picture = model.filterPictures[filter] { Image(decorative: picture, scale: 1).resizable().scaledToFill() } }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .padding(isSelected ? 3 : 0)
                    .overlay { if isSelected { RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.softWhite, lineWidth: 2) } }
                    .frame(width: 66, height: 66)
                Text(filter.title).scaledFont(10).foregroundStyle(isSelected ? Palette.softWhite : Palette.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(filter.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var markupPanel: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                EditorChip(title: "Pen", icon: "pencil.tip", isSelected: !isHighlighter) { isHighlighter = false }
                EditorChip(title: "Highlighter", icon: "highlighter", isSelected: isHighlighter) { isHighlighter = true }
                Spacer(minLength: 0)
                EditorChip(title: "Undo", icon: "arrow.uturn.backward") { model.update { _ = $0.strokes.popLast() } }
                    .disabled(model.edit.strokes.isEmpty)
                    .accessibilityLabel("Undo last stroke")
            }
            HStack(spacing: 0) {
                ForEach(MarkupInk.all) { option in
                    Button { ink = option.color } label: {
                        Circle()
                            .fill(Color(hex: option.color))
                            .overlay { Circle().strokeBorder(Palette.softWhite.opacity(0.25), lineWidth: 1) }
                            .padding(4)
                            .overlay { Circle().strokeBorder(option.color == ink ? Palette.softWhite : .clear, lineWidth: 2) }
                            .frame(width: 34, height: 34)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(option.name) ink")
                    .accessibilityAddTraits(option.color == ink ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, 12)
    }
}

private struct MarkupInk: Identifiable {
    let name: String
    let color: UInt32
    var id: String { name }

    static let all = [
        MarkupInk(name: "White", color: 0xFFFFFF), MarkupInk(name: "Black", color: 0x000000), MarkupInk(name: "Volt", color: 0xD4FF3F),
        MarkupInk(name: "Pink", color: 0xFF4F7A), MarkupInk(name: "Blue", color: 0x4FA3FF), MarkupInk(name: "Yellow", color: 0xFFD23F),
    ]
}

/// The crop as a bright frame with thirds. Drag inside to move it, a corner to resize it, or outside to start a new one.
private struct CropFrame: View {
    let model: PhotoEditorModel
    let bounds: CGRect
    let ratio: Double?

    private struct Drag {
        let kind: CropDrag
        let origin: CGPoint
        let start: CropBox
    }

    @State private var drag: Drag?

    var body: some View {
        let selection = (model.edit.crop ?? .full).rect(in: bounds)
        Canvas { context, _ in
            var shade = Path(bounds)
            shade.addRect(selection)
            context.fill(shade, with: .color(.black.opacity(0.67)), style: FillStyle(eoFill: true))
            var grid = Path()
            for part in [1.0 / 3, 2.0 / 3] {
                let x = selection.minX + selection.width * part, y = selection.minY + selection.height * part
                grid.move(to: CGPoint(x: x, y: selection.minY))
                grid.addLine(to: CGPoint(x: x, y: selection.maxY))
                grid.move(to: CGPoint(x: selection.minX, y: y))
                grid.addLine(to: CGPoint(x: selection.maxX, y: y))
            }
            context.stroke(grid, with: .color(.white.opacity(0.6)), lineWidth: 0.8)
            context.stroke(Path(selection), with: .color(Palette.softWhite.opacity(0.9)), lineWidth: 1)
            let arm = min(18, min(selection.width, selection.height) / 2)
            var corners = Path()
            for (x, dx) in [(selection.minX, arm), (selection.maxX, -arm)] {
                for (y, dy) in [(selection.minY, arm), (selection.maxY, -arm)] {
                    corners.move(to: CGPoint(x: x + dx, y: y))
                    corners.addLine(to: CGPoint(x: x, y: y))
                    corners.addLine(to: CGPoint(x: x, y: y + dy))
                }
            }
            context.stroke(corners, with: .color(Palette.softWhite), style: StrokeStyle(lineWidth: 3, lineCap: .square))
        }
        .contentShape(Rectangle())
        .gesture(gesture)
        .accessibilityElement()
        .accessibilityLabel("Crop frame")
        .accessibilityHint("Choose a shape below to crop without dragging.")
    }

    private var gesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                let drag = self.drag ?? begin(at: value.startLocation)
                self.drag = drag
                model.preview { $0.crop = drag.kind.crop(from: drag.start, origin: drag.origin, point: normalized(value.location), ratio: ratio) }
            }
            .onEnded { _ in
                if let drag, let crop = model.edit.crop, crop.isTooSmall { model.preview { $0.crop = drag.start } }
                drag = nil
                model.endGesture()
            }
    }

    private func begin(at point: CGPoint) -> Drag {
        let start = model.edit.crop ?? .full
        return Drag(kind: CropDrag(at: point, selection: start.rect(in: bounds)), origin: normalized(point), start: start)
    }

    private func normalized(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max((point.x - bounds.minX) / max(bounds.width, 1), 0), 1),
                y: min(max((point.y - bounds.minY) / max(bounds.height, 1), 0), 1))
    }
}

/// Draws a line under the finger, then hands it to the photo.
private struct DrawingArea: View {
    let model: PhotoEditorModel
    let preview: PhotoEditorModel.Preview
    let bounds: CGRect
    let color: UInt32
    let isHighlighter: Bool

    @State private var points: [CGPoint] = []

    private var width: CGFloat { isHighlighter ? 22 : 5 }

    var body: some View {
        Canvas { context, _ in
            guard let first = points.first else { return }
            var line = Path()
            line.move(to: first)
            if points.count == 1 { line.addLine(to: CGPoint(x: first.x + 0.01, y: first.y)) }
            for point in points.dropFirst() { line.addLine(to: point) }
            context.clip(to: Path(bounds))
            context.stroke(line, with: .color(Color(hex: color, opacity: isHighlighter ? MarkupStroke.highlighterOpacity : 1)),
                           style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    // The first touch replaces a line that is still waiting for its picture.
                    if value.translation == .zero { points = [value.location] }
                    else if let last = points.last, hypot(value.location.x - last.x, value.location.y - last.y) > 1 { points.append(value.location) }
                }
                .onEnded { _ in finish() }
        )
        // The new picture has the line in it.
        .onChange(of: preview.number) { points = [] }
        .accessibilityElement()
        .accessibilityLabel("Drawing area")
        .accessibilityIdentifier("editor-drawing")
    }

    private func finish() {
        guard let stroke = MarkupStroke(screenPoints: points, bounds: bounds, source: model.sourceSize, edit: preview.edit,
                                        screenWidth: width, color: color, isHighlighter: isHighlighter) else { return }
        model.update { $0.strokes.append(stroke) }
    }
}
