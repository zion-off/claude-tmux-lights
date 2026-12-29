import AppKit

/// What the bowls can feel of the outside world: the pointer, clicks, and the panel being carried around.
///
/// It only asks where the pointer and buttons are, and watches the app's own clicks, so it needs no
/// accessibility or input monitoring permission.
@MainActor
final class BowlSenses: ObservableObject {
    static let shared = BowlSenses()

    struct Reading {
        /// In screen coordinates.
        var pointer = CGPoint.zero
        var pointerStillFor = Double.infinity
        /// How fast the panel is moving, in points a second.
        var velocity = CGVector.zero
    }

    struct Tap {
        let serial: Int
        /// In screen coordinates.
        let point: CGPoint
    }

    private struct Press {
        let point: CGPoint
        let corner: CGPoint
        let time: TimeInterval
    }

    /// Whether any of the panel can be seen. There's no point swimming when it can't.
    @Published private(set) var isVisible = true
    private(set) var taps: [Tap] = []
    private(set) var tapCount = 0
    private(set) weak var window: NSWindow?

    private var reading = Reading()
    private var press: Press?
    private var readAt: TimeInterval = 0
    private var movedAt: TimeInterval = -.infinity
    private var corner: CGPoint?
    private var monitor: Any?
    private var observer: NSObjectProtocol?

    /// Starts feeling what happens to `window`.
    func watch(_ window: NSWindow) {
        self.window = window
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let window = self.window else { return }
                self.isVisible = window.occlusionState.contains(.visible)
            }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }
    }

    private func handle(_ event: NSEvent) {
        // A control-click opens the menu, so it isn't a tap.
        guard let window, event.window === window, !event.modifierFlags.contains(.control) else { return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        if event.type == .leftMouseDown {
            press(at: point, corner: Self.topLeft(of: window), time: Date.timeIntervalSinceReferenceDate)
        } else {
            release(at: point, corner: Self.topLeft(of: window), time: Date.timeIntervalSinceReferenceDate)
        }
    }

    /// The top left corner stays put when the panel is resized, so it only moves when the panel is carried.
    private static func topLeft(of window: NSWindow) -> CGPoint {
        CGPoint(x: window.frame.minX, y: window.frame.maxY)
    }

    func press(at point: CGPoint, corner: CGPoint, time: TimeInterval) {
        press = Press(point: point, corner: corner, time: time)
    }

    /// A quick press that went nowhere is a tap. Anything else was the panel being dragged.
    func release(at point: CGPoint, corner: CGPoint, time: TimeInterval) {
        guard let press else { return }
        self.press = nil
        guard hypot(point.x - press.point.x, point.y - press.point.y) < 4,
              hypot(corner.x - press.corner.x, corner.y - press.corner.y) < 2,
              time - press.time < 0.6
        else { return }
        tapCount += 1
        taps = (taps + [Tap(serial: tapCount, point: press.point)]).suffix(8)
    }

    /// Looks around, at most once a frame however many bowls ask.
    func read(at now: TimeInterval) -> Reading {
        let elapsed = now - readAt
        guard elapsed >= 1.0 / 60 else { return reading }
        readAt = now

        let pointer = NSEvent.mouseLocation
        if hypot(pointer.x - reading.pointer.x, pointer.y - reading.pointer.y) > 1 { movedAt = now }
        reading.pointer = pointer
        reading.pointerStillFor = now - movedAt

        guard let window else { return reading }
        let position = Self.topLeft(of: window)
        if let corner, elapsed < 0.2 {
            reading.velocity.dx = reading.velocity.dx * 0.35 + (position.x - corner.x) / elapsed * 0.65
            reading.velocity.dy = reading.velocity.dy * 0.35 + (position.y - corner.y) / elapsed * 0.65
        } else {
            reading.velocity = .zero
        }
        corner = position
        // Dragging a window can swallow the button coming up, so ask after it too.
        if press != nil, NSEvent.pressedMouseButtons & 1 == 0 { release(at: pointer, corner: position, time: now) }
        return reading
    }
}
