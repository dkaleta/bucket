import SwiftUI

#if os(iOS) || os(macOS)
@MainActor protocol MapNavigation: AnyObject {
    func drag(dx: CGFloat, dy: CGFloat, height: CGFloat)
    func pan(dx: CGFloat, dy: CGFloat, height: CGFloat)
    func zoom(verticalDelta: CGFloat)
    func zoom(by factor: CGFloat)
}
extension LiftMap: MapNavigation {}
#endif

#if os(iOS)
import UIKit

struct MapGestures: UIViewRepresentable {
    let map: any MapNavigation

    func makeCoordinator() -> Coordinator { Coordinator(map) }
    func makeUIView(context: Context) -> UIView {
        let surface = UIView()
        surface.isMultipleTouchEnabled = true
        let handler = context.coordinator
        let drag = UIPanGestureRecognizer(target: handler, action: #selector(Coordinator.drag(_:)))
        drag.maximumNumberOfTouches = 1
        drag.allowedScrollTypesMask = .all
        let pan = UIPanGestureRecognizer(target: handler, action: #selector(Coordinator.pan(_:)))
        pan.minimumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer(target: handler, action: #selector(Coordinator.pinch(_:)))
        for recognizer in [drag, pan, pinch] {
            recognizer.delegate = handler
            surface.addGestureRecognizer(recognizer)
        }
        return surface
    }
    func updateUIView(_ uiView: UIView, context: Context) {}

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let map: any MapNavigation
        init(_ map: any MapNavigation) { self.map = map }

        @objc func drag(_ g: UIPanGestureRecognizer) {
            guard g.state == .changed else { return }
            let d = g.translation(in: g.view)
            if g.modifierFlags.contains(.command) {
                map.zoom(verticalDelta: g.numberOfTouches == 0 ? d.y : -d.y)
            } else if g.numberOfTouches == 0 || g.modifierFlags.contains(.shift) {
                map.pan(dx: d.x, dy: d.y, height: g.view?.bounds.height ?? 1)
            } else {
                map.drag(dx: d.x, dy: d.y, height: g.view?.bounds.height ?? 1)
            }
            g.setTranslation(.zero, in: g.view)
        }
        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard g.state == .changed else { return }
            let d = g.translation(in: g.view)
            if g.modifierFlags.contains(.command) {
                map.zoom(verticalDelta: -d.y)
            } else if abs(d.x) + abs(d.y) > 0.1 {
                map.pan(dx: d.x, dy: d.y, height: g.view?.bounds.height ?? 1)
            }
            g.setTranslation(.zero, in: g.view)
        }
        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            guard g.state == .changed else { return }
            map.zoom(by: g.scale)
            g.scale = 1
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
#elseif os(macOS)
import AppKit

struct MapGestures: NSViewRepresentable {
    let map: any MapNavigation
    func makeNSView(context: Context) -> Surface { Surface(map) }
    func updateNSView(_ view: Surface, context: Context) {}

    final class Surface: NSView {
        let map: any MapNavigation
        init(_ map: any MapNavigation) { self.map = map; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func mouseDragged(with event: NSEvent) {
            if event.modifierFlags.contains(.command) {
                map.zoom(verticalDelta: -event.deltaY)
            } else if event.modifierFlags.contains(.shift) {
                map.pan(dx: event.deltaX, dy: event.deltaY, height: bounds.height)
            } else {
                map.drag(dx: event.deltaX, dy: event.deltaY, height: bounds.height)
            }
        }
        override func magnify(with event: NSEvent) { map.zoom(by: 1 + event.magnification) }
        override func scrollWheel(with event: NSEvent) {
            if event.hasPreciseScrollingDeltas && event.modifierFlags.contains(.command) {
                map.zoom(verticalDelta: event.scrollingDeltaY)
            } else if event.hasPreciseScrollingDeltas {
                map.pan(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY, height: bounds.height)
            } else {
                map.zoom(by: exp(event.scrollingDeltaY * 0.08))
            }
        }
    }
}
#endif
