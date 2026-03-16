import AppKit
import CoreGraphics
import QuartzCore
import Foundation

class SlimeView: NSView {
    // Core components
    private let physics: SlimePhysics
    private let state: SlimeState
    private let renderer = SlimeRenderer()
    private let windowTracker = WindowTracker()

    // Timing
    private var displayLink: CVDisplayLink?
    private var lastTime: Double = 0

    // Mouse
    private var mousePos: CGPoint = .zero
    private var lastMousePos: CGPoint = .zero
    private var mouseSpeed: CGFloat = 0
    private var cursorDragVelocity: CGFloat = 0
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalMouseDownMonitor: Any?
    private var globalMouseUpMonitor: Any?
    private var localMouseDownMonitor: Any?
    private var isDraggingSlime: Bool = false
    private var dragOffset: CGPoint = .zero

    // Platforms cache
    private var platforms: [CGRect] = []

    // Actual slime movement speed (computed from position delta, not velocity)
    private var prevSlimePos: CGPoint = .zero
    private var actualSlimeSpeed: CGFloat = 0

    override init(frame frameRect: NSRect) {
        physics = SlimePhysics(screenBounds: frameRect)
        state = SlimeState()
        state.screenPerimeter = (frameRect.width + frameRect.height) * 2
        state.lastPosition = physics.position
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        let rect = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        physics = SlimePhysics(screenBounds: rect)
        state = SlimeState()
        state.screenPerimeter = (rect.width + rect.height) * 2
        state.lastPosition = physics.position
        super.init(coder: coder)
        setup()
    }

    deinit {
        if let dl = displayLink {
            CVDisplayLinkStop(dl)
        }
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = localMouseMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = globalMouseDownMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = globalMouseUpMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = localMouseDownMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    private func setup() {
        // Fully transparent view
        wantsLayer = true
        layer?.backgroundColor = CGColor.clear

        // Track mouse
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)

        installMouseMonitors()
        mousePos = currentMousePosition()
        lastMousePos = mousePos
        prevSlimePos = physics.position

        // Start display link
        startDisplayLink()
    }

    // MARK: - Display Link

    private func startDisplayLink() {
        var link: CVDisplayLink?
        CVDisplayLinkCreateWithActiveCGDisplays(&link)
        guard let dl = link else { return }
        displayLink = dl

        CVDisplayLinkSetOutputCallback(dl, { _, _, _, _, _, userInfo in
            let view = Unmanaged<SlimeView>.fromOpaque(userInfo!).takeUnretainedValue()
            DispatchQueue.main.async {
                view.tick(time: CACurrentMediaTime())
            }
            return kCVReturnSuccess
        }, Unmanaged.passUnretained(self).toOpaque())

        CVDisplayLinkStart(dl)
    }

    // MARK: - Update Loop

    private func tick(time: Double) {
        if lastTime == 0 {
            lastTime = time
            return
        }
        let dt = min(time - lastTime, 1.0 / 30.0)  // cap at ~33ms, never skip big chunks
        lastTime = time

        // Keep global cursor position in sync even when window ignores mouse events.
        mousePos = currentMousePosition()

        // Mouse speed
        let dm = CGPoint(x: mousePos.x - lastMousePos.x, y: mousePos.y - lastMousePos.y)
        let rawSpeed = sqrt(dm.x * dm.x + dm.y * dm.y) / CGFloat(dt)
        mouseSpeed = mouseSpeed * 0.7 + rawSpeed * 0.3
        lastMousePos = mousePos

        // Get platforms (cached internally at 0.5s intervals)
        platforms = windowTracker.getPlatforms(forScreenHeight: bounds.height)

        if isDraggingSlime {
            updateDraggedSlimePosition()
        }

        // State update first (checks stamina)
        state.update(
            dt: dt,
            physics: physics,
            mousePos: mousePos,
            mouseSpeed: mouseSpeed,
            isBeingDragged: isDraggingSlime
        )

        // Physics update (physics handles exhausted/nap/rage internally)
        if !isDraggingSlime {
            physics.update(
                dt: dt,
                screenBounds: bounds,
                platforms: platforms,
                mousePos: mousePos,
                isExhausted: state.isExhausted,
                isRaging: state.isRaging,
                wantsNap: state.wantsNap
            )
        }

        if !isDraggingSlime {
            applyCursorWeightDrag(dt: dt)
        }

        // Compute actual movement speed from position delta.
        let posDelta = hypot(physics.position.x - prevSlimePos.x, physics.position.y - prevSlimePos.y)
        let rawSlimeSpeed = dt > 0 ? posDelta / CGFloat(dt) : 0
        actualSlimeSpeed = actualSlimeSpeed * 0.7 + rawSlimeSpeed * 0.3
        prevSlimePos = physics.position

        // Redraw
        setNeedsDisplay(bounds)
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Clear the entire view (transparent)
        ctx.clear(dirtyRect)

        // Draw slime
        renderer.draw(
            in: ctx,
            at: physics.position,
            squashX: state.squashX,
            squashY: state.squashY,
            rotation: physics.rotation,
            emotion: state.emotion,
            slimeColor: state.slimeColor,
            stamina: state.visualStamina,
            mousePos: mousePos,
            wobblePhase: state.wobblePhase,
            moveSpeed: actualSlimeSpeed
        )
    }

    // MARK: - Mouse Tracking

    override func mouseMoved(with event: NSEvent) {
        mousePos = event.locationInWindow
    }

    override func mouseDown(with event: NSEvent) {
        let local = event.locationInWindow
        handleMouseDown(at: local)
    }

    func setOwnWindowID(_ id: CGWindowID) {
        windowTracker.setOwnWindowID(id)
    }

    private func installMouseMonitors() {
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] event in
            self?.mousePos = event.locationInWindow
            return event
        }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] _ in
            self?.mousePos = self?.currentMousePosition() ?? .zero
        }

        localMouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            guard let self else { return event }
            let point = event.locationInWindow
            if event.type == .leftMouseDown {
                self.handleMouseDown(at: point)
            } else if event.type == .leftMouseUp {
                self.endDraggingSlime()
            }
            return event
        }

        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            guard let self else { return }
            self.handleMouseDown(at: self.currentMousePosition())
        }

        globalMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            self?.endDraggingSlime()
        }
    }

    private func currentMousePosition() -> CGPoint {
        let globalPoint = NSEvent.mouseLocation
        if let window = window {
            return window.convertPoint(fromScreen: globalPoint)
        }
        return globalPoint
    }

    private func applyCursorWeightDrag(dt: Double) {
        guard physics.grabbedCursor && !isDraggingSlime else {
            cursorDragVelocity = 0
            return
        }

        // Cursor slowly gets pulled down while slime hangs on it.
        cursorDragVelocity = min(880, cursorDragVelocity + 520 * CGFloat(dt))
        var target = CGPoint(
            x: physics.position.x,
            y: mousePos.y - cursorDragVelocity * CGFloat(dt)
        )

        target.x = clamp(target.x, bounds.minX + 3, bounds.maxX - 3)
        target.y = clamp(target.y, bounds.minY + 8, bounds.maxY - 8)

        mousePos = target
        warpCursor(toLocal: target)
    }

    private func handleMouseDown(at point: CGPoint) {
        guard isPointOnSlime(point) else { return }
        mousePos = point
        state.registerTapOnSlime()
        beginDraggingSlime(at: point)
    }

    private func beginDraggingSlime(at point: CGPoint) {
        isDraggingSlime = true
        dragOffset = CGPoint(x: physics.position.x - point.x, y: physics.position.y - point.y)
        physics.grabbedCursor = false
        physics.grabTimer = 0
        physics.velocity = .zero
        cursorDragVelocity = 0
    }

    private func endDraggingSlime() {
        guard isDraggingSlime else { return }
        isDraggingSlime = false
        cursorDragVelocity = 0
        settleSlimeSurfaceAfterDrag()
    }

    private func updateDraggedSlimePosition() {
        var next = CGPoint(
            x: mousePos.x + dragOffset.x,
            y: mousePos.y + dragOffset.y
        )
        next.x = clamp(next.x, bounds.minX + physics.slimeR, bounds.maxX - physics.slimeR)
        next.y = clamp(next.y, bounds.minY + physics.slimeR, bounds.maxY - physics.slimeR)

        physics.position = next
        physics.velocity = .zero
        physics.surface = .none
    }

    private func settleSlimeSurfaceAfterDrag() {
        let p = physics.position
        let r = physics.slimeR
        let threshold: CGFloat = 4

        if p.y <= bounds.minY + r + threshold {
            physics.position.y = bounds.minY + r
            physics.surface = .floor
        } else if p.y >= bounds.maxY - r - threshold {
            physics.position.y = bounds.maxY - r
            physics.surface = .ceiling
        } else if p.x <= bounds.minX + r + threshold {
            physics.position.x = bounds.minX + r
            physics.surface = .wallLeft
        } else if p.x >= bounds.maxX - r - threshold {
            physics.position.x = bounds.maxX - r
            physics.surface = .wallRight
        } else {
            physics.surface = .none
        }
    }

    private func isPointOnSlime(_ point: CGPoint) -> Bool {
        let dx = point.x - physics.position.x
        let dy = point.y - physics.position.y
        return sqrt(dx * dx + dy * dy) <= physics.slimeR + 14
    }

    private func warpCursor(toLocal point: CGPoint) {
        guard let window = window else { return }
        let screenPoint = window.convertPoint(toScreen: point)
        let screenFrame = window.screen?.frame ?? NSScreen.main?.frame ?? .zero

        // CGWarpMouseCursorPosition uses top-left origin.
        let warpPoint = CGPoint(x: screenPoint.x, y: screenFrame.maxY - screenPoint.y)
        CGWarpMouseCursorPosition(warpPoint)
    }

    private func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        max(lo, min(hi, v))
    }

    override var isFlipped: Bool { return false }
    override var isOpaque: Bool { return false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }
}
