import AppKit

enum Format {
    /// "$12.34", or "$12" when cents are turned off in Settings.
    static func dollars(_ value: Double, cents: Bool = Settings.showCents) -> String {
        String(format: cents ? "$%.2f" : "$%.0f", value)
    }
}

/// Brings a window of this accessory (Dock-less) app in front of other apps.
func bringToFront() {
    // The cooperative NSApp.activate() can leave the first-launch Settings window behind other apps on macOS 14+.
    NSApp.activate(ignoringOtherApps: true)
}

enum StatusImage {
    /// A small pie (0...1 filled clockwise from 12 o'clock) followed by `text`.
    /// Returned as a template image so macOS tints it for light/dark menu bars.
    static func make(fraction: Double, text: String) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let textSize = (text as NSString).size(withAttributes: attributes)
        let pie: CGFloat = 14, gap: CGFloat = 5, height: CGFloat = 18
        let image = NSImage(size: NSSize(width: pie + gap + ceil(textSize.width) + 2, height: height), flipped: false) { _ in
            NSColor.black.set()
            let rect = NSRect(x: 1, y: (height - pie) / 2, width: pie - 2, height: pie - 2)
            let ring = NSBezierPath(ovalIn: rect)
            ring.lineWidth = 1
            ring.stroke()
            let filled = min(max(fraction, 0), 1)
            if filled >= 1 {
                NSBezierPath(ovalIn: rect).fill()
            } else if filled > 0 {
                let center = NSPoint(x: rect.midX, y: rect.midY)
                let wedge = NSBezierPath()
                wedge.move(to: center)
                wedge.appendArc(withCenter: center, radius: rect.width / 2,
                                startAngle: 90, endAngle: 90 - 360 * filled, clockwise: true)
                wedge.close()
                wedge.fill()
            }
            (text as NSString).draw(at: NSPoint(x: pie + gap, y: (height - textSize.height) / 2),
                                    withAttributes: attributes)
            return true
        }
        image.isTemplate = true
        return image
    }
}
