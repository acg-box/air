import AppKit
import SwiftUI

@MainActor func testPreviewGeometry() {
    // Check the rendered image, including its position inside the available reading area.
    for (width, height) in [(440, 1_456), (1_350, 344), (960, 960), (48, 32), (100, 600)] {
        let size = NSSize(width: width, height: height)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        var pane = ReadingPane()
        pane.thumbnail = image
        pane.imageLimit = max(size.width, size.height)
        let view = pane.frame(width: 372, height: 230)
        guard let rendered = ImageRenderer(content: view).cgImage else {
            preconditionFailure("Missing preview image.")
        }
        let bitmap = NSBitmapImageRep(cgImage: rendered)
        let scale = min(1, 348 / size.width, 206 / size.height)
        func checkAxis(_ length: Int, expected: CGFloat, at: (Int) -> NSColor?) {
            let ink = (0..<length).filter { (at($0)?.alphaComponent ?? 0) > 0.5 }
            guard let first = ink.first, let last = ink.last else { preconditionFailure("Empty preview.") }
            precondition(abs(first - (length - 1 - last)) <= 1, "Unbalanced margins for \(size).")
            precondition(abs(CGFloat(ink.count) - expected) <= 1, "Unexpected scale for \(size).")
        }
        checkAxis(372, expected: size.width * scale) { bitmap.colorAt(x: $0, y: 115) }
        checkAxis(230, expected: size.height * scale) { bitmap.colorAt(x: 186, y: $0) }
    }

    // Install after layout, as happens when SwiftUI replaces a settings page.
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 340, height: 200))
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .legacy
    scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 800))
    scroll.layoutSubtreeIfNeeded()
    AirScroller.install(on: scroll)
    guard let bar = scroll.verticalScroller as? AirScroller else { preconditionFailure() }
    precondition(bar.isEnabled && (0.23...0.27).contains(bar.knobProportion))
    AirScroller.install(on: scroll)
    precondition(scroll.verticalScroller === bar)
    scroll.scrollerStyle = .overlay
    precondition(scroll.scrollerStyle == .overlay && bar.scrollerStyle == .overlay)
}
