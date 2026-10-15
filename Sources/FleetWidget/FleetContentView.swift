import AppKit
import FleetWidgetCore

/// One rendered session row.
struct FleetRow {
    let session: LiveSession
    /// The session has alerted for the status it is in and the user has not
    /// returned to it yet. Used to hold a finished session at full prominence.
    let isLatched: Bool

    var appearance: SessionAppearance {
        return SessionAppearance(status: session.status, isLatched: isLatched)
    }

    /// Clicking the row can take the user to a terminal. A background job with
    /// no terminal attached has nowhere to go.
    var isNavigable: Bool {
        return session.terminalPid != nil
    }
}

/// How loudly a row is drawn. Idle is the common resting state, so an untiered
/// widget becomes a uniform block the eye learns to skip.
private enum Prominence {
    case attention  // needs the user right now
    case active     // working
    case resting    // parked

    var alpha: CGFloat {
        switch self {
        case .attention: return 1.0
        case .active:    return 0.85
        case .resting:   return 0.42
        }
    }
}

final class FleetContentView: NSView {
    // Layout
    static let panelWidth: CGFloat = 252
    static let headerHeight: CGFloat = 26
    static let rowHeight: CGFloat = 40
    static let bottomPadding: CGFloat = 8
    private static let spritePixel: CGFloat = 3
    static let blockedAmber = NSColor(srgbRed: 1.00, green: 0.72, blue: 0.25, alpha: 1)
    private static let spriteInset: CGFloat = 12

    var rows: [FleetRow] = [] {
        didSet {
            // The list can change under a resting pointer; re-resolve what it is over.
            if let point = lastPointer { updateHover(at: point) } else { hoveredIndex = nil }
            needsDisplay = true
        }
    }
    var isMuted: Bool = false { didSet { needsDisplay = true } }

    var onToggleMute: (() -> Void)?
    var onQuit: (() -> Void)?
    /// A row was clicked (pressed and released without dragging).
    var onActivateRow: ((FleetRow) -> Void)?

    /// How far the pointer may travel before a press on a row becomes a drag.
    private static let dragThreshold: CGFloat = 3

    private var frameIndex: Int = 0
    /// Row under the pointer, when that row is navigable.
    private(set) var hoveredIndex: Int? { didSet { if hoveredIndex != oldValue { needsDisplay = true } } }
    /// Control hit regions, recomputed on each draw. Not private so the
    /// interaction self-test can verify them against the drawn glyphs.
    private(set) var muteHitRect: NSRect = .zero
    private(set) var quitHitRect: NSRect = .zero

    override var isFlipped: Bool { return true }

    /// Height the panel needs for the current rows.
    static func height(forRowCount count: Int) -> CGFloat {
        let bodyRows = max(count, 1) // the empty state occupies one row
        return headerHeight + CGFloat(bodyRows) * rowHeight + bottomPadding
    }

    /// Advances sprite animation. Driven by the app's redraw timer.
    func advanceFrame() {
        frameIndex = frameIndex &+ 1
        needsDisplay = true
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let now = Date()

        drawBackground(in: context)
        drawHeader(in: context)

        if rows.isEmpty {
            drawEmptyState()
            return
        }
        for (index, row) in rows.enumerated() {
            let top = FleetContentView.headerHeight + CGFloat(index) * FleetContentView.rowHeight
            draw(row: row, index: index, top: top, now: now, in: context)
        }
    }

    private func drawBackground(in context: CGContext) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6)
        NSColor(srgbRed: 0.05, green: 0.06, blue: 0.08, alpha: 0.94).setFill()
        path.fill()
        NSColor(srgbRed: 0.30, green: 0.34, blue: 0.40, alpha: 0.55).setStroke()
        path.lineWidth = 1
        path.stroke()
        _ = context
    }

    private func drawHeader(in context: CGContext) {
        let titleFont = NSFont.monospacedSystemFont(ofSize: 9, weight: .bold)
        // The header takes the colour of the most urgent thing in the list, so the
        // widget reads at a glance even before the rows are scanned.
        let titleColor: NSColor
        if rows.contains(where: { $0.appearance == .blocked }) {
            titleColor = FleetContentView.blockedAmber
        } else if rows.contains(where: { $0.appearance == .done }) {
            titleColor = SpritePalette.claudeOrange
        } else {
            titleColor = NSColor(srgbRed: 0.55, green: 0.60, blue: 0.68, alpha: 1.0)
        }

        // The mark carries the same colour as the title, so the header reads as a
        // single status indicator rather than a logo next to some text.
        let markPixel: CGFloat = 2
        let markSide = CGFloat(ClaudeMark.compact.count) * markPixel
        PixelRenderer.draw(
            bitmap: ClaudeMark.compact,
            topLeft: CGPoint(x: 11, y: (FleetContentView.headerHeight - markSide) / 2),
            pixelSize: markPixel,
            palette: ClaudeMark.palette(tinted: titleColor),
            alpha: 1.0,
            in: context)

        ("FLEET" as NSString).draw(
            at: NSPoint(x: 11 + markSide + 7, y: 9),
            withAttributes: [.font: titleFont, .foregroundColor: titleColor])

        // Controls, right-aligned. Mute has no home outside the panel, and quit
        // belongs beside it: reaching for the menu bar means leaving the widget.
        let controlFont = NSFont.monospacedSystemFont(ofSize: 8, weight: .semibold)
        let dim = NSColor(srgbRed: 0.50, green: 0.55, blue: 0.62, alpha: 1.0)

        let quitText = "X" as NSString
        let quitSize = quitText.size(withAttributes: [.font: controlFont])
        let quitOrigin = NSPoint(x: bounds.width - 12 - quitSize.width, y: 10)
        quitText.draw(at: quitOrigin, withAttributes: [.font: controlFont, .foregroundColor: dim])
        quitHitRect = NSRect(x: quitOrigin.x - 5, y: 4, width: quitSize.width + 10, height: 18)

        let muteText = (isMuted ? "MUTE" : "SND") as NSString
        let muteSize = muteText.size(withAttributes: [.font: controlFont])
        let muteOrigin = NSPoint(x: quitOrigin.x - 10 - muteSize.width, y: 10)
        let muteColor = isMuted
            ? NSColor(srgbRed: 0.85, green: 0.42, blue: 0.38, alpha: 1.0) : dim
        muteText.draw(at: muteOrigin, withAttributes: [.font: controlFont, .foregroundColor: muteColor])
        muteHitRect = NSRect(x: muteOrigin.x - 5, y: 4, width: muteSize.width + 10, height: 18)

        // Hairline under the header.
        NSColor(srgbRed: 0.25, green: 0.28, blue: 0.34, alpha: 0.7).setFill()
        NSRect(x: 8, y: FleetContentView.headerHeight - 1,
               width: bounds.width - 16, height: 1).fill()
    }

    private func drawEmptyState() {
        let font = NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
        let color = NSColor(srgbRed: 0.45, green: 0.48, blue: 0.55, alpha: 0.75)
        let text = "no claude sessions" as NSString
        let size = text.size(withAttributes: [.font: font])
        text.draw(
            at: NSPoint(x: (bounds.width - size.width) / 2,
                        y: FleetContentView.headerHeight + FleetContentView.rowHeight / 2 - size.height / 2),
            withAttributes: [.font: font, .foregroundColor: color])
    }

    private func draw(row: FleetRow, index: Int, top: CGFloat, now: Date, in context: CGContext) {
        let appearance = row.appearance
        let alpha = prominence(for: row).alpha
        let isHovered = index == hoveredIndex

        if isHovered {
            let highlight = NSRect(x: 4, y: top + 2, width: bounds.width - 8,
                                   height: FleetContentView.rowHeight - 4)
            NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.06).setFill()
            NSBezierPath(roundedRect: highlight, xRadius: 4, yRadius: 4).fill()
        }

        // Sprite, vertically centred in the row.
        let frames = Sprite.frames(for: appearance)
        let bitmap = frames[frameIndex % frames.count]
        let spriteSide = CGFloat(Sprite.side) * FleetContentView.spritePixel

        // Only a blocked session bounces. A finished one is prominent but still,
        // so its occasional glance is the only movement drawing the eye.
        let bounce: CGFloat = (appearance == .blocked && frameIndex % 2 == 0) ? -2 : 0
        let spriteTop = top + (FleetContentView.rowHeight - spriteSide) / 2 + bounce

        PixelRenderer.draw(
            bitmap: bitmap,
            topLeft: CGPoint(x: FleetContentView.spriteInset, y: spriteTop),
            pixelSize: FleetContentView.spritePixel,
            palette: SpritePalette.palette(for: appearance),
            alpha: alpha,
            in: context)

        let textX = FleetContentView.spriteInset + spriteSide + 12
        let rightEdge = bounds.width - 12

        // Background jobs carry a tag on the label line: they have no terminal
        // window, so the user should not go looking for one.
        var labelLimit = rightEdge - textX
        if isHovered {
            labelLimit -= drawGoToHint(rightEdge: rightEdge, top: top) + 6
        } else if row.session.kind == .background {
            labelLimit -= drawBackgroundTag(rightEdge: rightEdge, top: top, alpha: alpha) + 6
        }

        // Label.
        let labelFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
        let labelColor = NSColor(srgbRed: 0.88, green: 0.91, blue: 0.95, alpha: alpha)
        let label = truncate(row.session.label, font: labelFont, maxWidth: labelLimit)
        (label as NSString).draw(
            at: NSPoint(x: textX, y: top + 7),
            withAttributes: [.font: labelFont, .foregroundColor: labelColor])

        // Elapsed, right-aligned on the caption line.
        let captionFont = NSFont.monospacedSystemFont(ofSize: 8.5, weight: .regular)
        var captionLimit = rightEdge - textX
        if let elapsed = row.session.elapsedInStatus(at: now) {
            let text = format(elapsed: elapsed) as NSString
            let size = text.size(withAttributes: [.font: captionFont])
            text.draw(
                at: NSPoint(x: rightEdge - size.width, y: top + 21),
                withAttributes: [
                    .font: captionFont,
                    .foregroundColor: NSColor(srgbRed: 0.55, green: 0.60, blue: 0.68, alpha: alpha),
                ])
            captionLimit -= (size.width + 8)
        }

        // Caption.
        let captionColor = captionTint(for: row).withAlphaComponent(alpha)
        let caption = truncate(captionText(for: row), font: captionFont, maxWidth: captionLimit)
        (caption as NSString).draw(
            at: NSPoint(x: textX, y: top + 21),
            withAttributes: [.font: captionFont, .foregroundColor: captionColor])
    }

    /// Draws the `BG` tag right-aligned on the label line. Returns its width.
    private func drawBackgroundTag(rightEdge: CGFloat, top: CGFloat, alpha: CGFloat) -> CGFloat {
        let font = NSFont.monospacedSystemFont(ofSize: 7, weight: .bold)
        let color = FleetContentView.backgroundTagColor.withAlphaComponent(alpha)
        let text = "BG" as NSString
        let size = text.size(withAttributes: [.font: font])
        let tag = NSRect(x: rightEdge - size.width - 6, y: top + 7,
                         width: size.width + 6, height: 11)
        // Square corners and a hard 1pt outline, in keeping with the pixel art.
        color.setStroke()
        let outline = NSBezierPath(rect: tag.insetBy(dx: 0.5, dy: 0.5))
        outline.lineWidth = 1
        outline.stroke()
        text.draw(
            at: NSPoint(x: tag.minX + 3, y: tag.midY - size.height / 2),
            withAttributes: [.font: font, .foregroundColor: color])
        return tag.width
    }

    /// Draws the hover hint right-aligned on the label line. Returns its width.
    /// Always at full strength, so it reads even on a dimmed, resting row.
    private func drawGoToHint(rightEdge: CGFloat, top: CGFloat) -> CGFloat {
        let font = NSFont.monospacedSystemFont(ofSize: 8, weight: .semibold)
        let text = "Go to agent ›" as NSString
        let size = text.size(withAttributes: [.font: font])
        text.draw(
            at: NSPoint(x: rightEdge - size.width, y: top + 8.5),
            // Not Claude orange: that colour is reserved for the finished state.
            withAttributes: [.font: font, .foregroundColor: NSColor(srgbRed: 0.88, green: 0.91, blue: 0.95, alpha: 1)])
        return size.width
    }

    static let backgroundTagColor = NSColor(srgbRed: 0.62, green: 0.55, blue: 0.78, alpha: 1)

    // MARK: - Row presentation

    private func prominence(for row: FleetRow) -> Prominence {
        // A finished session stays prominent until the user goes back to it,
        // which is exactly when the alert latch clears.
        if row.appearance.needsUser { return .attention }
        if row.appearance == .busy { return .active }
        return .resting
    }

    private func captionText(for row: FleetRow) -> String {
        let status = statusCaption(for: row)
        return row.session.kind == .background ? "bg job · \(status)" : status
    }

    private func statusCaption(for row: FleetRow) -> String {
        switch row.appearance {
        case .blocked:
            if let reason = row.session.waitingFor, !reason.isEmpty {
                return "YOUR TURN · \(reason)"
            }
            return "YOUR TURN"
        case .busy:    return "working"
        case .done:    return "DONE"
        case .idle:    return "idle"
        case .shell:   return "shell running"
        case .unknown: return "unknown state"
        }
    }

    private func captionTint(for row: FleetRow) -> NSColor {
        switch row.appearance {
        case .blocked: return FleetContentView.blockedAmber
        case .done:    return SpritePalette.claudeOrange
        case .busy:    return NSColor(srgbRed: 0.45, green: 0.80, blue: 0.75, alpha: 1)
        default:       return NSColor(srgbRed: 0.55, green: 0.60, blue: 0.68, alpha: 1)
        }
    }

    private func format(elapsed: TimeInterval) -> String {
        let total = Int(elapsed)
        if total < 3600 {
            return String(format: "%d:%02d", total / 60, total % 60)
        }
        return String(format: "%dh %02dm", total / 3600, (total % 3600) / 60)
    }

    private func truncate(_ text: String, font: NSFont, maxWidth: CGFloat) -> String {
        guard maxWidth > 0 else { return "" }
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        if (text as NSString).size(withAttributes: attributes).width <= maxWidth { return text }

        var result = text
        while !result.isEmpty {
            result.removeLast()
            let candidate = result + "…"
            if (candidate as NSString).size(withAttributes: attributes).width <= maxWidth {
                return candidate
            }
        }
        return ""
    }

    // MARK: - Interaction

    // MARK: - Hover

    private var hoverArea: NSTrackingArea?
    private var lastPointer: NSPoint?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = hoverArea { removeTrackingArea(area) }
        // `.activeAlways`: the panel never becomes key and the app is never
        // active, so any narrower option would never deliver a single event.
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        lastPointer = nil
        hoveredIndex = nil
        NSCursor.arrow.set()
    }

    /// Resolves the navigable row under `point` and sets the pointer to match.
    /// Cursor rects are not used: they only apply while the window is key.
    func updateHover(at point: NSPoint) {
        lastPointer = point
        if let index = rowIndex(at: point), rows[index].isNavigable {
            hoveredIndex = index
            NSCursor.pointingHand.set()
        } else {
            hoveredIndex = nil
            NSCursor.arrow.set()
        }
    }

    // Moving is handled explicitly below, so a press on a row can still become
    // a click instead of the window server starting a drag.
    override var mouseDownCanMoveWindow: Bool { return false }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if handleClick(at: point) { return }

        guard let index = rowIndex(at: point) else {
            // Header and padding drag the panel. `performDrag` on a
            // non-activating panel moves the window without stealing focus
            // from the frontmost app.
            window?.performDrag(with: event)
            return
        }
        NSLog("FleetWidget: press on row %d", index)
        trackRowPress(row: rows[index])
    }

    /// Follows a press on a row until release: a release in place is a click,
    /// movement past the threshold drags the panel instead.
    private func trackRowPress(row: FleetRow) {
        guard let window = window else { return }
        let start = NSEvent.mouseLocation
        let origin = window.frame.origin
        var dragging = false

        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp {
                if !dragging && row.isNavigable { onActivateRow?(row) }
                updateHover(at: convert(next.locationInWindow, from: nil))
                return
            }
            let now = NSEvent.mouseLocation
            let dx = now.x - start.x, dy = now.y - start.y
            if !dragging && hypot(dx, dy) < FleetContentView.dragThreshold { continue }
            if !dragging { NSCursor.closedHand.set() }
            dragging = true
            window.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
        }
    }

    /// Index of the session row under a point in view coordinates, if any.
    func rowIndex(at point: NSPoint) -> Int? {
        let offset = point.y - FleetContentView.headerHeight
        guard offset >= 0, point.x >= 0, point.x <= bounds.width else { return nil }
        let index = Int(offset / FleetContentView.rowHeight)
        return index < rows.count ? index : nil
    }

    /// Routes a click in view coordinates to a control.
    /// Returns true when a control consumed it, false when it should drag.
    @discardableResult
    func handleClick(at point: NSPoint) -> Bool {
        if muteHitRect.contains(point) {
            onToggleMute?()
            return true
        }
        if quitHitRect.contains(point) {
            onQuit?()
            return true
        }
        return false
    }
}
