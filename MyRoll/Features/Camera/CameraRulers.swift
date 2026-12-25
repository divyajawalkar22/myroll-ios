import SwiftUI

// The zoom chips, the zoom dial and the shutter-speed ruler. Android equivalents: `CameraZoom.kt` and `CameraRuler.kt`.

/// Tap a chip to jump. Hold or slide to open the dial and zoom smoothly.
struct ZoomChips: View {
    let zoom: Double
    let stops: [Double]
    let minimum: Double
    let maximum: Double
    let onZoom: (Double) -> Void
    @Binding var isDialOpen: Bool

    @State private var start: Double?
    @State private var hold: Task<Void, Never>?
    @State private var lastStop: Double?
    @GestureState private var isTouched = false

    private static let chip: CGFloat = 34, gap: CGFloat = 4

    var body: some View {
        let active = CameraZoom.activeStop(stops, zoom: zoom)
        HStack(spacing: Self.gap) {
            ForEach(stops, id: \.self) { stop in
                let isActive = stop == active
                let text = isActive && abs(zoom - stop) > 0.05 ? CameraZoom.label(zoom) : CameraZoom.chipLabel(stop)
                Text(text)
                    .font(.system(size: text.count > 3 ? 10 : 12, weight: .heavy))
                    .foregroundStyle(isActive ? Palette.lime : Palette.softWhite)
                    .frame(width: Self.chip, height: Self.chip)
                    .background(isActive ? Palette.softWhite.opacity(0.18) : .clear, in: Circle())
            }
        }
        .padding(3)
        .background(CameraColors.chip, in: RoundedRectangle(cornerRadius: 20))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isTouched) { _, state, _ in state = true }
                .onChanged(drag)
                .onEnded(end)
        )
        // iOS can take the touch away without ending it.
        .onChange(of: isTouched) { if !isTouched { finish() } }
        .accessibilityElement()
        .accessibilityLabel("Zoom")
        .accessibilityValue(CameraZoom.label(zoom))
        .accessibilityAdjustableAction { direction in
            let next = direction == .increment ? stops.first { $0 > zoom + 0.05 } : stops.last { $0 < zoom - 0.05 }
            if let next { onZoom(next) }
        }
    }

    private func drag(_ value: DragGesture.Value) {
        if start == nil {
            start = zoom
            lastStop = stops.first { abs($0 - zoom) < 0.05 }
            hold = Task {
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { isDialOpen = true }
            }
        }
        if abs(value.translation.width) > 5 { isDialOpen = true }
        guard isDialOpen, let start else { return }
        let next = CameraZoom.dragged(from: start, by: Double(value.translation.width), minimum: minimum, maximum: maximum)
        onZoom(next)
        // A light tick when passing a chip's zoom.
        let near = stops.first { abs(log($0) - log(next)) < 0.03 }
        if let near, near != lastStop { Haptics.tick() }
        lastStop = near
    }

    private func end(_ value: DragGesture.Value) {
        if !isDialOpen, !stops.isEmpty {
            let index = Int((value.startLocation.x - 3) / (Self.chip + Self.gap))
            onZoom(stops[min(max(index, 0), stops.count - 1)])
        }
        finish()
    }

    private func finish() {
        hold?.cancel()
        hold = nil
        start = nil
        isDialOpen = false
    }
}

/// Marks that slide under a lime needle while zooming.
struct ZoomDial: View {
    let zoom: Double
    let minimum: Double
    let maximum: Double

    var body: some View {
        let ticks = CameraZoom.ticks(minimum: minimum, maximum: maximum)
        Canvas { context, size in
            let here = log2(max(zoom, 0.1))
            for tick in ticks {
                let x = size.width / 2 + CGFloat((log2(max(tick.zoom, 0.1)) - here) * CameraZoom.pointsPerDoubling)
                guard x > -20, x < size.width + 20 else { continue }
                context.fill(Path(CGRect(x: x - 1, y: 10, width: 2, height: tick.isMajor ? 22 : 12)),
                             with: .color(Palette.softWhite.opacity(tick.isMajor ? 0.85 : 0.5)))
                if let label = tick.label {
                    context.draw(Text(label).font(.system(size: 11, weight: .heavy)).foregroundColor(Palette.muted),
                                 at: CGPoint(x: x, y: size.height - 6), anchor: .bottom)
                }
            }
            context.fill(Path(roundedRect: CGRect(x: size.width / 2 - 1.5, y: 6, width: 3, height: 30), cornerRadius: 1.5), with: .color(Palette.lime))
        }
        .frame(height: 64)
        .background(CameraColors.dial)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Values that slide under a lime needle. Drag, flick or tap one.
struct ValueRuler: View {
    let values: [String]
    let selected: Int
    var isEnabled = true
    let label: String
    let onSelect: (Int) -> Void

    @State private var position = 0.0
    @State private var start: Double?
    @State private var ticked = 0
    private static let step = 64.0

    private var last: Int { max(values.count - 1, 0) }

    var body: some View {
        GeometryReader { geo in
            RulerMarks(values: values, position: position, step: Self.step)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let from = start ?? position
                            start = from
                            guard abs(value.translation.width) > 6 else { return }
                            position = min(max(from - Double(value.translation.width) / Self.step, -0.3), Double(last) + 0.3)
                            tick()
                        }
                        .onEnded { value in
                            start = nil
                            let target: Double
                            if abs(value.translation.width) > 6 {
                                target = position - Double(value.velocity.width) * 0.12 / Self.step
                            } else {
                                // A tap: the value under the finger.
                                target = position + Double(value.location.x - geo.size.width / 2) / Self.step
                            }
                            settle(min(max(Int(target.rounded()), 0), last))
                        }
                )
        }
        .frame(height: 60)
        .background(Palette.panelRaised, in: RoundedRectangle(cornerRadius: 18))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .opacity(isEnabled ? 1 : 0.4)
        .allowsHitTesting(isEnabled)
        .onAppear {
            position = Double(selected)
            ticked = selected
        }
        .onChange(of: selected) {
            guard start == nil, Int(position.rounded()) != selected else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { position = Double(selected) }
            ticked = selected
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(values.indices.contains(selected) ? values[selected] : "")
        .accessibilityAdjustableAction { direction in
            settle(min(max(selected + (direction == .increment ? 1 : -1), 0), last))
        }
    }

    private func tick() {
        let nearest = min(max(Int(position.rounded()), 0), last)
        guard nearest != ticked else { return }
        ticked = nearest
        Haptics.tick()
    }

    private func settle(_ target: Int) {
        guard isEnabled else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { position = Double(target) }
        if target != ticked { Haptics.tick() }
        ticked = target
        if target != selected { onSelect(target) }
    }
}

private struct RulerMarks: View, Animatable {
    let values: [String]
    var position: Double
    let step: Double

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let chosen = min(max(Int(position.rounded()), 0), max(values.count - 1, 0))
            for index in values.indices {
                let x = size.width / 2 + CGFloat((Double(index) - position) * step)
                guard x > -CGFloat(step), x < size.width + CGFloat(step) else { continue }
                context.fill(Path(CGRect(x: x - 1, y: 8, width: 2, height: 16)), with: .color(.white.opacity(0.85)))
                if index < values.count - 1 {
                    for part in 1...3 {
                        let between = x + CGFloat(step * Double(part) / 4)
                        context.fill(Path(CGRect(x: between - 0.75, y: 8, width: 1.5, height: 8)), with: .color(.white.opacity(0.35)))
                    }
                }
                context.draw(
                    Text(values[index]).font(.system(size: 13, weight: .heavy)).foregroundColor(index == chosen ? Palette.lime : Palette.muted),
                    at: CGPoint(x: x, y: size.height - 7), anchor: .bottom
                )
            }
            context.fill(Path(roundedRect: CGRect(x: size.width / 2 - 1.5, y: 4, width: 3, height: 26), cornerRadius: 1.5), with: .color(Palette.lime))
        }
    }
}
