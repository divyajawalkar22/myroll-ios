import SwiftUI

/// Pinch up to 8×, drag to look around, double-tap for 2×. Used by photos and videos in the sorter.
struct ZoomableMedia<Content: View>: View {
    /// Size of the photo or video itself; only its proportions matter.
    let contentSize: CGSize
    /// Leaving the page puts the zoom back.
    let isCurrent: Bool
    @Binding var isZoomed: Bool
    /// True while two fingers are pinching, so the sorter doesn't turn the page.
    @Binding var isPinching: Bool
    @ViewBuilder let content: (_ scale: CGFloat) -> Content
    var onTap: () -> Void = {}

    private struct PinchStart {
        let scale: CGFloat
        let offset: CGSize
        let focus: CGPoint
    }

    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var pinchStart: PinchStart?
    /// Where the picture was when the finger came down.
    @State private var panStart: CGSize?
    @GestureState private var magnifying = false
    @GestureState private var panning = false

    var body: some View {
        GeometryReader { geo in
            content(scale)
                .frame(width: geo.size.width, height: geo.size.height)
                .scaleEffect(scale)
                .offset(offset)
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(count: 2)
                        .onEnded { toggle(at: $0.location, in: geo.size) }
                        .exclusively(before: TapGesture().onEnded { onTap() })
                )
                .simultaneousGesture(magnify(in: geo.size))
                .simultaneousGesture(pan(in: geo.size), including: scale > 1 ? .all : .subviews)
        }
        .clipped()
        .onChange(of: magnifying) {
            isPinching = magnifying
            if !magnifying {
                pinchStart = nil
                if scale < 1.02 { reset() }
            }
        }
        .onChange(of: panning) { if !panning { panStart = nil } }
        .onChange(of: isCurrent) { if !isCurrent { reset() } }
    }

    private func focus(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2)
    }

    private func zoom(to new: CGFloat, from start: PinchStart, in size: CGSize) {
        let moved = ViewerZoom.offset(start.offset, from: start.scale, to: new, focus: start.focus)
        scale = new
        offset = ViewerZoom.clamped(moved, scale: new, content: contentSize, in: size)
        if isZoomed != (new > 1) { isZoomed = new > 1 }
    }

    private func magnify(in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($magnifying) { _, state, _ in state = true }
            .onChanged { value in
                let start = pinchStart ?? PinchStart(scale: scale, offset: offset, focus: focus(value.startLocation, in: size))
                pinchStart = start
                zoom(to: ViewerZoom.scale(start.scale * value.magnification), from: start, in: size)
            }
    }

    private func pan(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($panning) { _, state, _ in state = true }
            .onChanged { value in
                guard !magnifying else {
                    panStart = nil
                    return
                }
                let start = panStart ?? CGSize(width: offset.width - value.translation.width, height: offset.height - value.translation.height)
                panStart = start
                let moved = CGSize(width: start.width + value.translation.width, height: start.height + value.translation.height)
                offset = ViewerZoom.clamped(moved, scale: scale, content: contentSize, in: size)
            }
    }

    private func toggle(at point: CGPoint, in size: CGSize) {
        withAnimation(.easeOut(duration: 0.2)) {
            if scale > 1 {
                reset()
            } else {
                zoom(to: 2, from: PinchStart(scale: 1, offset: .zero, focus: focus(point, in: size)), in: size)
            }
        }
    }

    private func reset() {
        scale = 1
        offset = .zero
        if isZoomed { isZoomed = false }
    }
}
