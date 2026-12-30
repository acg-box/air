import AppKit

@MainActor func testArtwork() {
    let resources = URL(filePath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Resources")
    func artwork(_ path: String, size: Int) -> NSImage {
        guard let image = NSImage(contentsOf: resources.appending(path: path)),
            image.size == NSSize(width: size, height: size)
        else { preconditionFailure("Invalid artwork for \(path).") }
        return image
    }

    let icon = ["Lift", "Wing", "Tail"].map { artwork("Air.icon/Assets/\($0).svg", size: 1_024) }
    checkInsets(icon, size: 1_024, expected: 224)

    // One point of padding at 18 pt spans 10 viewBox units or two Retina pixels.
    let menu = artwork("AirMenuTemplate.svg", size: 36)
    checkInsets([menu], size: 180, expected: 10)
    checkInsets([menu], size: 36, expected: 2)
    checkInsets([menu], size: 18, expected: 1)
}

@MainActor private func checkInsets(_ layers: [NSImage], size: Int, expected: Int) {
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let canvas = CGRect(x: 0, y: 0, width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    for layer in layers {
        layer.draw(in: canvas)
    }
    context.flush()

    let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
    var insets = [size, size, size, size]
    for y in 0..<size {
        for x in 0..<size where pixels[(y * size + x) * 4 + 3] >= 128 {
            insets[0] = min(insets[0], x)
            insets[1] = min(insets[1], size - 1 - x)
            insets[2] = min(insets[2], y)
            insets[3] = min(insets[3], size - 1 - y)
        }
    }
    precondition(
        insets.allSatisfy { abs($0 - expected) <= 1 },
        "Expected \(expected) ± 1 px at \(size) px. Got \(insets) (left, right, top, bottom).")
}
