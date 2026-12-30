// Draws an app's icon the way the system shows it. Usage: icon-pictures.swift The.app folder
import AppKit

let icon = NSWorkspace.shared.icon(forFile: CommandLine.arguments[1])
for size in [16, 32, 64, 128, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        guard let picture = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { exit(1) }
        picture.size = NSSize(width: size, height: size)
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        icon.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        let name = "icon-\(size)\(scale == 2 ? "@2x" : "").png"
        try picture.representation(using: .png, properties: [:])?
            .write(to: URL(filePath: CommandLine.arguments[2]).appending(path: name))
    }
}
