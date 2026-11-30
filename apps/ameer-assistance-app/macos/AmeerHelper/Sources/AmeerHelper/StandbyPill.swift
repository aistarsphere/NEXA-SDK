import AppKit

/// The standby island: a tiny dark pill merged with the notch (or hanging
/// under the menu bar on a display without one), drawn by the helper so
/// standby needs no Flutter engine. Static drawing: nothing repaints while
/// idle. Same colours and shape as AMEER's island (dark pill, Mocha accent).
final class StandbyPill {
    enum Look { case listening, paused, attention, waking }

    /// AMEER dark palette primary (LabeebPalette.dark.primary, 0xFFBD9075).
    static let accent = NSColor(srgbRed: 0xBD / 255, green: 0x90 / 255, blue: 0x75 / 255, alpha: 1)

    private let panel: NSPanel
    private let view = PillView()
    private(set) var anchor: IslandAnchor?
    var onClick: (() -> Void)?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.contentView = view
        view.onClick = { [weak self] in self?.onClick?() }
    }

    var isVisible: Bool { panel.isVisible }

    func show(on screen: NSScreen, look: Look) {
        let a = IslandAnchor.of(screen)
        view.look = look
        view.notched = a.notch != nil
        let size: NSSize
        if let n = a.notch {
            // The notch plus a small "ear" each side for the status dot.
            size = NSSize(width: n.width + 2 * PillView.ear, height: n.height)
        } else {
            size = NSSize(width: 96, height: 22)
        }
        let frame = a.frame(size)
        if anchor != a || panel.frame != frame { panel.setFrame(frame, display: true) }
        anchor = a
        view.toolTip = look == .paused ? "AMEER — paused" : "AMEER — say «أمير»"
        view.needsDisplay = true
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }
}

private final class PillView: NSView {
    static let ear: CGFloat = 26
    var look: StandbyPill.Look = .listening
    var notched = false
    var onClick: (() -> Void)?

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with event: NSEvent) { onClick?() }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        let path: NSBezierPath
        if notched {
            // Flat top flush with the screen edge, rounded bottom like the notch.
            let r = min(10, b.height / 2)
            path = NSBezierPath()
            path.move(to: NSPoint(x: b.minX, y: b.maxY))
            path.line(to: NSPoint(x: b.maxX, y: b.maxY))
            path.line(to: NSPoint(x: b.maxX, y: b.minY + r))
            path.appendArc(withCenter: NSPoint(x: b.maxX - r, y: b.minY + r), radius: r, startAngle: 0, endAngle: 270, clockwise: true)
            path.line(to: NSPoint(x: b.minX + r, y: b.minY))
            path.appendArc(withCenter: NSPoint(x: b.minX + r, y: b.minY + r), radius: r, startAngle: 270, endAngle: 180, clockwise: true)
            path.close()
        } else {
            path = NSBezierPath(roundedRect: b, xRadius: b.height / 2, yRadius: b.height / 2)
        }
        NSColor.black.setFill()
        path.fill()

        let color: NSColor = switch look {
        case .listening, .waking: StandbyPill.accent
        case .paused: NSColor(white: 0.45, alpha: 1)
        case .attention: NSColor.systemOrange
        }
        // A small status dot in the right ear (the notch itself hides the middle).
        let d: CGFloat = look == .waking ? 10 : 6
        let cx = notched ? b.maxX - PillView.ear / 2 : b.maxX - 14
        let dot = NSRect(x: cx - d / 2, y: b.midY - d / 2, width: d, height: d)
        color.setFill()
        NSBezierPath(ovalIn: dot).fill()
        // Left: three bars in the accent (the voice orb's family), static.
        let lx = notched ? b.minX + PillView.ear / 2 - 6 : b.minX + 10
        for (k, h) in [CGFloat(5), 9, 5].enumerated() {
            let bar = NSRect(x: lx + CGFloat(k) * 5, y: b.midY - h / 2, width: 2.5, height: h)
            color.withAlphaComponent(0.85).setFill()
            NSBezierPath(roundedRect: bar, xRadius: 1.25, yRadius: 1.25).fill()
        }
        if !notched {
            let s = NSAttributedString(string: "AMEER", attributes: [
                .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
                .foregroundColor: NSColor(white: 0.9, alpha: 1),
            ])
            let sz = s.size()
            s.draw(at: NSPoint(x: b.midX - sz.width / 2 + 2, y: b.midY - sz.height / 2))
        }
    }
}
