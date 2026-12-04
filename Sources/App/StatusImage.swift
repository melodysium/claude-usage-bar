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

enum StatusImage {
    /// A small pie followed by `text`. The pie fills clockwise from 12 o'clock up to `fraction`, all in `pieColor`
    /// (how the month's spend compares with the month's pace), and `text` is drawn in `textColor` (how today's spend
    /// compares with today's budget). Either color is the menu bar's own when nil.
    ///
    /// When `todayFraction` is more than 0, a thin see-through line marks where today's slice begins, so a large
    /// share of the month's spend coming from today shows at a glance. Pass 0 to leave the pie unmarked.
    /// Not a template image (it has color), so the drawing adapts to the menu bar's light or dark appearance itself.
    static func make(fraction: Double, todayFraction: Double = 0, pieColor: BudgetColor? = nil,
                     textColor: BudgetColor? = nil, text: String) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let textSize = (text as NSString).size(withAttributes: [.font: font])
        let pie: CGFloat = 14, gap: CGFloat = 5, height: CGFloat = 18
        return NSImage(size: NSSize(width: pie + gap + ceil(textSize.width) + 2, height: height), flipped: false) { _ in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let plain = NSColor.labelColor
            let fillColor = pieColor?.nsColor(dark: dark) ?? plain
            let todayColor = textColor?.nsColor(dark: dark) ?? plain

            let rect = NSRect(x: 1, y: (height - pie) / 2, width: pie - 2, height: pie - 2)
            plain.set()
            let ring = NSBezierPath(ovalIn: rect)
            ring.lineWidth = 1
            ring.stroke()

            let end = min(max(fraction, 0), 1)
            fill(rect, from: 0, to: end, color: fillColor)

            // Today's slice is the last stretch of the filled part. Past the limit that is the end of the circle.
            let start = max(end - min(max(todayFraction, 0), 1), 0)
            if todayFraction > 0, start > 0, start < end { divide(rect, at: start) }

            (text as NSString).draw(at: NSPoint(x: pie + gap, y: (height - textSize.height) / 2),
                                    withAttributes: [.font: font, .foregroundColor: todayColor])
            return true
        }
    }

    /// Cuts a thin see-through line from the center of the pie to its edge, at a fraction (0...1, clockwise from
    /// 12 o'clock). It erases rather than paints, so it reads on both light and dark menu bars.
    private static func divide(_ rect: NSRect, at fraction: Double) {
        guard let context = NSGraphicsContext.current else { return }
        context.saveGraphicsState()
        defer { context.restoreGraphicsState() }
        context.compositingOperation = .clear
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let angle = (90 - 360 * fraction) * .pi / 180
        let line = NSBezierPath()
        line.move(to: center)
        line.line(to: NSPoint(x: center.x + cos(angle) * rect.width / 2, y: center.y + sin(angle) * rect.width / 2))
        line.lineWidth = 1.2
        line.stroke()
    }

    /// Fills the part of the pie between two fractions (0...1, clockwise from 12 o'clock).
    private static func fill(_ rect: NSRect, from a: Double, to b: Double, color: NSColor) {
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
