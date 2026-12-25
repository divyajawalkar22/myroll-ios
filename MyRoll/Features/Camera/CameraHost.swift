import SwiftUI
import UIKit

extension View {
    /// Slides the camera in over the tabs while `AppRouter.isCameraOpen`.
    func cameraHost() -> some View { modifier(CameraHost()) }

    /// Opens the camera with a swipe to the right on a scrolling page.
    func swipeRightToOpenCamera(_ action: @escaping () -> Void) -> some View {
        background(CameraSwipe(action: action).accessibilityHidden(true))
    }
}

private struct CameraHost: ViewModifier {
    @Environment(AppRouter.self) private var router
    @Environment(PhotoLibrary.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewer: ViewerRequest?
    /// A new shot that MyRoll's own list doesn't have yet.
    @State private var awaitedShot: String?

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(router.isCameraOpen)
            .overlay {
                if router.isCameraOpen {
                    CameraScreen(isCovered: viewer != nil, onClose: { router.isCameraOpen = false }, onOpenShot: open)
                        .transition(reduceMotion ? .opacity : .move(edge: .leading))
                }
            }
            .animation(router.isCameraOpen ? .spring(response: 0.4, dampingFraction: 0.88) : .easeOut(duration: 0.22), value: router.isCameraOpen)
            .mediaViewer($viewer)
            .onChange(of: router.isCameraOpen) { awaitedShot = nil }
            .onChange(of: library.revision) {
                if let awaitedShot, library.itemsByID[awaitedShot] != nil { open(awaitedShot) }
            }
            .task(id: scenePhase) {
                // Shots that couldn't be saved before, also from before a crash.
                if scenePhase == .active { await CameraSaver.shared.retryWaiting() }
            }
    }

    private func open(_ shotID: String) {
        guard !library.isTrashed(shotID) else { return }
        guard library.itemsByID[shotID] != nil else {
            awaitedShot = shotID
            library.refresh()
            return
        }
        awaitedShot = nil
        viewer = ViewerRequest(items: library.items, startID: shotID)
    }
}

/// Adds the swipe to the page's own scroll view, so scrolling, rows and buttons keep working.
private struct CameraSwipe: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder, context: Context) { view.action = action }

    final class Finder: UIView, UIGestureRecognizerDelegate {
        var action: () -> Void = {}
        private weak var page: UIScrollView?
        private lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(moved))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            return pan
        }()

        /// Same distance as Android.
        private static let distance: CGFloat = 72
        /// The left edge belongs to iOS's own swipe back.
        private static let edge: CGFloat = 30

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("Not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var parent = superview
            while let view = parent, !(view is UIScrollView) { parent = view.superview }
            guard let found = parent as? UIScrollView, found !== page else { return }
            page?.removeGestureRecognizer(pan)
            page = found
            found.addGestureRecognizer(pan)
        }

        @objc private func moved() {
            guard pan.state == .changed, let page else { return }
            let way = pan.translation(in: page)
            guard way.x > Self.distance, way.x > abs(way.y) * 1.4 else { return }
            // Ends this swipe, so it opens the camera once.
            pan.isEnabled = false
            pan.isEnabled = true
            action()
        }

        override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard gesture === pan, let page else { return true }
            let speed = pan.velocity(in: page), way = pan.translation(in: page)
            let start = pan.location(in: nil).x - way.x
            return start >= Self.edge && speed.x > 0 && speed.x > abs(speed.y) * 1.4
        }

        /// A row that scrolls sideways keeps its own swipes.
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let current = view, current !== page {
                if let row = current as? UIScrollView, row.contentSize.width > row.bounds.width + 1 { return false }
                view = current.superview
            }
            return true
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other === page?.panGestureRecognizer
        }
    }
}
