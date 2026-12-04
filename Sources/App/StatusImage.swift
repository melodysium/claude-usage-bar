import AppKit

/// Brings a window of this accessory (Dock-less) app in front of other apps.
func bringToFront() {
    // The cooperative NSApp.activate() can leave the first-launch Settings window behind other apps on macOS 14+.
    NSApp.activate(ignoringOtherApps: true)
}

extension BudgetColor {
    /// `muted` is the lower-saturation version used for days that are over. Brightness is lowered a little on light
    /// backgrounds, where full-strength yellow and green wash out.
    func nsColor(dark: Bool, muted: Bool = false) -> NSColor {
        NSColor(hue: hue, saturation: saturation * (muted ? 0.45 : 1), brightness: brightness * (dark ? 1 : 0.8), alpha: 1)
    }
}

/// Draws the menu bar item from resolved elements: left to right in list order, a fixed gap between them.
enum StatusImage {
    private static let height: CGFloat = 18
    private static let gap: CGFloat = 5
    private static let pie: CGFloat = 14
    private static let barLong: CGFloat = 26, barShort: CGFloat = 8
    private static let dot: CGFloat = 8
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)

    /// Not a template image (it has color), so the drawing adapts to the menu bar's light or dark appearance itself.
    /// With no elements it draws a small empty pie, so the item stays there to click.
    static func make(_ elements: [ResolvedElement]) -> NSImage {
        if elements.isEmpty { return fallbackGlyph() }
        let widths = elements.map { width(of: $0) }
        let total = widths.reduce(0, +) + gap * CGFloat(elements.count - 1) + 2
        return NSImage(size: NSSize(width: ceil(total), height: height), flipped: false) { _ in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            var x: CGFloat = 1
            for (element, w) in zip(elements, widths) {
                draw(element, at: x, dark: dark)
                x += w + gap
            }
            return true
        }
    }

    // MARK: Measuring

    private static func textWidth(_ text: String) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }

    private static func bodyWidth(_ e: ResolvedElement) -> CGFloat {
        switch e.type {
        case .usageText, .budgetText, .percentText, .remainingText: return textWidth(e.text)
        case .pie, .ring: return pie
        case .barHorizontal: return barLong
        case .barVertical: return barShort
        case .dot: return dot
        }
    }

    private static func width(of e: ResolvedElement) -> CGFloat { textWidth(e.prefix.text) + bodyWidth(e) + textWidth(e.suffix.text) }

    // MARK: Drawing

    private static func nsColor(_ color: ResolvedColor, dark: Bool) -> NSColor {
        switch color {
        case .menuBar: return .labelColor
        case .neutral: return .secondaryLabelColor
        case .curve(let curve): return curve.nsColor(dark: dark)
        case .fixed(let hex):
            return NSColor(srgbRed: CGFloat(hex.red) / 255, green: CGFloat(hex.green) / 255, blue: CGFloat(hex.blue) / 255, alpha: 1)
        }
    }

    private static func drawText(_ text: String, at x: CGFloat, color: NSColor) {
        guard !text.isEmpty else { return }
        let size = (text as NSString).size(withAttributes: [.font: font])
        (text as NSString).draw(at: NSPoint(x: x, y: (height - size.height) / 2), withAttributes: [.font: font, .foregroundColor: color])
    }

    private static func draw(_ e: ResolvedElement, at start: CGFloat, dark: Bool) {
        let color = nsColor(e.color, dark: dark)
        let plain = NSColor.labelColor
        var x = start
        drawText(e.prefix.text, at: x, color: e.prefix.usesElementColor ? color : plain)
        x += textWidth(e.prefix.text)
        switch e.type {
        case .usageText, .budgetText, .percentText, .remainingText:
            drawText(e.text, at: x, color: color)
        case .pie:
            drawPie(in: NSRect(x: x + 1, y: (height - pie) / 2 + 1, width: pie - 2, height: pie - 2), e, color: color, plain: plain)
        case .ring:
            drawRing(in: NSRect(x: x + 1, y: (height - pie) / 2 + 1, width: pie - 2, height: pie - 2), e, color: color, plain: plain)
        case .barHorizontal:
            drawBar(in: NSRect(x: x + 0.5, y: (height - barShort) / 2, width: barLong - 1, height: barShort), vertical: false, e, color: color, plain: plain)
        case .barVertical:
            drawBar(in: NSRect(x: x + 0.5, y: (height - pie) / 2, width: barShort - 1, height: pie), vertical: true, e, color: color, plain: plain)
        case .dot:
            color.set()
            NSBezierPath(ovalIn: NSRect(x: x, y: (height - dot) / 2, width: dot, height: dot)).fill()
        }
        x += bodyWidth(e)
        drawText(e.suffix.text, at: x, color: e.suffix.usesElementColor ? color : plain)
    }

    /// Where today's slice of a fill begins (0...1), or nil when it should not be marked.
    private static func markerStart(_ e: ResolvedElement) -> Double? {
        let end = min(max(e.fill, 0), 1)
        let start = max(end - min(max(e.todayFraction, 0), 1), 0)
        return e.todayFraction > 0 && start > 0 && start < end ? start : nil
    }

    private static func drawPie(in rect: NSRect, _ e: ResolvedElement, color: NSColor, plain: NSColor) {
        plain.set()
        let outline = NSBezierPath(ovalIn: rect)
        outline.lineWidth = 1
        outline.stroke()
        guard !e.outlineOnly else { return }
        fillWedge(rect, from: 0, to: min(max(e.fill, 0), 1), color: color)
        if let start = markerStart(e) { cutRadius(rect, at: start, from: 0) }
    }

    private static func drawRing(in rect: NSRect, _ e: ResolvedElement, color: NSColor, plain: NSColor) {
        let thickness: CGFloat = 3.5
        plain.withAlphaComponent(0.35).set()
        let track = NSBezierPath(ovalIn: rect.insetBy(dx: thickness / 2, dy: thickness / 2))
        track.lineWidth = thickness
        track.stroke()
        guard !e.outlineOnly else { return }
        let end = min(max(e.fill, 0), 1)
        if end > 0 {
            color.set()
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let arc: NSBezierPath
            if end >= 1 {
                arc = NSBezierPath(ovalIn: rect.insetBy(dx: thickness / 2, dy: thickness / 2))
            } else {
                arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: rect.width / 2 - thickness / 2, startAngle: 90, endAngle: 90 - 360 * end, clockwise: true)
            }
            arc.lineWidth = thickness
            arc.stroke()
        }
        if let start = markerStart(e) { cutRadius(rect, at: start, from: rect.width / 2 - thickness) }
    }

    private static func drawBar(in rect: NSRect, vertical: Bool, _ e: ResolvedElement, color: NSColor, plain: NSColor) {
        plain.set()
        let outline = NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5)
        outline.lineWidth = 1
        outline.stroke()
        guard !e.outlineOnly else { return }
        let end = CGFloat(min(max(e.fill, 0), 1))
        let inner = rect.insetBy(dx: 1, dy: 1)
        color.set()
        if vertical {
            NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: inner.height * end).fill()
        } else {
            NSRect(x: inner.minX, y: inner.minY, width: inner.width * end, height: inner.height).fill()
        }
        if let start = markerStart(e) {
            guard let context = NSGraphicsContext.current else { return }
            context.saveGraphicsState()
            defer { context.restoreGraphicsState() }
            context.compositingOperation = .clear
            let line = NSBezierPath()
            let at = CGFloat(start)
            if vertical {
                line.move(to: NSPoint(x: inner.minX, y: inner.minY + inner.height * at))
                line.line(to: NSPoint(x: inner.maxX, y: inner.minY + inner.height * at))
            } else {
                line.move(to: NSPoint(x: inner.minX + inner.width * at, y: inner.minY))
                line.line(to: NSPoint(x: inner.minX + inner.width * at, y: inner.maxY))
            }
            line.lineWidth = 1.2
            line.stroke()
        }
    }

    /// A small empty pie: what the item shows when it has no elements.
    private static func fallbackGlyph() -> NSImage {
        NSImage(size: NSSize(width: pie + 2, height: height), flipped: false) { _ in
            NSColor.labelColor.set()
            let outline = NSBezierPath(ovalIn: NSRect(x: 1, y: (height - pie) / 2 + 1, width: pie - 2, height: pie - 2))
            outline.lineWidth = 1
            outline.stroke()
            NSBezierPath(ovalIn: NSRect(x: pie / 2 - 1, y: height / 2 - 1.5, width: 3, height: 3)).fill()
            return true
        }
    }

    /// Cuts a thin see-through line along a radius at a fraction (0...1, clockwise from 12 o'clock), starting
    /// `inner` points from the center. It erases rather than paints, so it reads on both light and dark menu bars.
    private static func cutRadius(_ rect: NSRect, at fraction: Double, from inner: CGFloat) {
        guard let context = NSGraphicsContext.current else { return }
        context.saveGraphicsState()
        defer { context.restoreGraphicsState() }
        context.compositingOperation = .clear
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let angle = (90 - 360 * fraction) * .pi / 180
        let line = NSBezierPath()
        line.move(to: NSPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
        line.line(to: NSPoint(x: center.x + cos(angle) * rect.width / 2, y: center.y + sin(angle) * rect.width / 2))
        line.lineWidth = 1.2
        line.stroke()
    }

    /// Fills the part of the pie between two fractions (0...1, clockwise from 12 o'clock).
    private static func fillWedge(_ rect: NSRect, from a: Double, to b: Double, color: NSColor) {
        guard b > a else { return }
        color.set()
        if b - a >= 1 {
            NSBezierPath(ovalIn: rect).fill()
            return
        }
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let wedge = NSBezierPath()
        wedge.move(to: center)
        wedge.appendArc(withCenter: center, radius: rect.width / 2,
                        startAngle: 90 - 360 * a, endAngle: 90 - 360 * b, clockwise: true)
        wedge.close()
        wedge.fill()
    }
}
