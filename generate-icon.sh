#!/bin/zsh
# Draws Resources/AppIcon.svg at every size macOS asks for and packs them into Resources/AppIcon.icns.
# Run it again after changing the SVG, and commit both files.
set -e
cd "${0:A:h}"
WORK="$(mktemp -d)"
ICONSET="$WORK/AppIcon.iconset"
mkdir "$ICONSET"

cat > "$WORK/render.swift" <<'SWIFT'
import AppKit

let arguments = CommandLine.arguments
guard let image = NSImage(contentsOfFile: arguments[1]) else { fatalError("cannot read \(arguments[1])") }

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ) else { fatalError("cannot make a \(pixels)px bitmap") }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()

        guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("cannot encode PNG") }
        let suffix = scale == 2 ? "@2x" : ""
        let path = "\(arguments[2])/icon_\(size)x\(size)\(suffix).png"
        try png.write(to: URL(fileURLWithPath: path))
    }
}
SWIFT

swift "$WORK/render.swift" Resources/AppIcon.svg "$ICONSET"
iconutil --convert icns "$ICONSET" --output Resources/AppIcon.icns
rm -rf "$WORK"
echo "Wrote Resources/AppIcon.icns"
