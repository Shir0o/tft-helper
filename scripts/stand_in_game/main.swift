// Stands in for the standalone TFT client in scripts/check_auto_record.sh: an
// app with TFT's bundle ID and one window whose picture keeps changing.
import AppKit

final class MovingView: NSView {
    private var step = 0

    override func draw(_ dirtyRect: NSRect) {
        step += 1
        NSColor(hue: CGFloat(step % 100) / 100, saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
        bounds.fill()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(
    contentRect: NSRect(x: 100, y: 100, width: 800, height: 450),
    styleMask: [.titled], backing: .buffered, defer: false
)
window.title = "Teamfight Tactics"
let view = MovingView()
window.contentView = view
window.orderFrontRegardless()
Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in view.needsDisplay = true }
app.run()
