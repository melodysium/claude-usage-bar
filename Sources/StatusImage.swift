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
    /// A small pie followed by `text`. The pie fills clockwise from 12 o'clock: first `fraction - todayFraction`
    /// in the menu bar's own color, then a slice for today (`todayFraction`) and the text in `tint`.
    /// Not a template image (it has color), so the drawing adapts to the menu bar's light or dark appearance itself.
    static func make(fraction: Double, todayFraction: Double = 0, tint: BudgetColor? = nil, text: String) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let textSize = (text as NSString).size(withAttributes: [.font: font])
        let pie: CGFloat = 14, gap: CGFloat = 5, height: CGFloat = 18
        return NSImage(size: NSSize(width: pie + gap + ceil(textSize.width) + 2, height: height), flipped: false) { _ in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let plain = NSColor.labelColor
            let todayColor = tint?.nsColor(dark: dark) ?? plain

            let rect = NSRect(x: 1, y: (height - pie) / 2, width: pie - 2, height: pie - 2)
            plain.set()
            let ring = NSBezierPath(ovalIn: rect)
            ring.lineWidth = 1
            ring.stroke()

            let end = min(max(fraction, 0), 1)
            // Today's slice is the last stretch of the filled part. Past the limit that is the end of the circle.
            let start = max(end - min(max(todayFraction, 0), 1), 0)
            fill(rect, from: 0, to: start, color: plain)
            fill(rect, from: start, to: end, color: todayColor)

            (text as NSString).draw(at: NSPoint(x: pie + gap, y: (height - textSize.height) / 2),
                                    withAttributes: [.font: font, .foregroundColor: todayColor])
            return true
        }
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
