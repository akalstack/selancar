// Draws Resources/Selancar.icns. Run from the project folder: swift scripts/make-icon.swift
import AppKit

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    let plate = CGPath(
        roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.addPath(plate)
    context.clip()
    func color(_ hex: UInt32) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
    context.setFillColor(color(0xE9F1EE))
    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    // Three swells, each one closer and darker.
    for (height, lift, hex) in [(560.0, 120.0, 0x8CCFC2), (430, 105, 0x2FA196), (290, 90, 0x0B5F5C)] as [(CGFloat, CGFloat, UInt32)] {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 60, y: 0))
        path.addLine(to: CGPoint(x: 60, y: height - lift))
        path.addCurve(
            to: CGPoint(x: 964, y: height),
            control1: CGPoint(x: 400, y: height - lift * 1.9), control2: CGPoint(x: 560, y: height + lift * 2.4))
        path.addLine(to: CGPoint(x: 964, y: 0))
        path.closeSubpath()
        context.addPath(path)
        context.setFillColor(color(hex))
        context.fillPath()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let set = URL(fileURLWithPath: "build/Selancar.iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", "Resources/Selancar.icns"]
try tool.run()
tool.waitUntilExit()
