// Draws the WinHabit app icon at 1024x1024.  Usage: swift tools/make_icon.swift out.png
import AppKit

let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

// Standard macOS icon plate: 824pt rounded square centred on the canvas, with a soft shadow.
let plate = NSRect(x: 100, y: 100, width: 824, height: 824)
let platePath = NSBezierPath(roundedRect: plate, xRadius: 186, yRadius: 186)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.32).cgColor)
rgb(0x3B3FD8).setFill()
platePath.fill()
ctx.restoreGState()
NSGradient(colors: [rgb(0x58A0FF), rgb(0x3F5BEA), rgb(0x3A2FC4)], atLocations: [0, 0.55, 1],
           colorSpace: .sRGB)!.draw(in: platePath, angle: -90)

// A screen split into a snapped half and two quarters.
let left: CGFloat = 232, bottom: CGFloat = 282, w: CGFloat = 560, h: CGFloat = 460, gap: CGFloat = 22
let halfW = (w - gap) / 2, halfH = (h - gap) / 2
func pane(_ r: NSRect, _ alpha: CGFloat) {
    NSColor.white.withAlphaComponent(alpha).setFill()
    NSBezierPath(roundedRect: r, xRadius: 40, yRadius: 40).fill()
}
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0x1B1670, 0.45).cgColor)
pane(NSRect(x: left, y: bottom, width: halfW, height: h), 1.0)
ctx.restoreGState()
pane(NSRect(x: left + halfW + gap, y: bottom + halfH + gap, width: halfW, height: halfH), 0.55)
pane(NSRect(x: left + halfW + gap, y: bottom, width: halfW, height: halfH), 0.30)

// Window buttons on the focused pane.
for i in 0..<3 {
    rgb(0x3F5BEA, i == 0 ? 0.95 : 0.35).setFill()
    NSBezierPath(ovalIn: NSRect(x: left + 34 + CGFloat(i) * 44, y: bottom + h - 64, width: 28, height: 28)).fill()
}

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
