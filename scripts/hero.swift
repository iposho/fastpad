// Рисует Resources/hero.png для README:
//   swift scripts/hero.swift
import AppKit

let size = NSSize(width: 1600, height: 640)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func color(_ hex: Int) -> NSColor {
    NSColor(deviceRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
let paper = color(0xF6F5F1), ink = color(0x0F0F0F), blue = color(0x1A5FE6), red = color(0xEC5030)

/// Координаты от левого верхнего угла.
func block(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: NSColor) {
    fill.setFill()
    NSRect(x: x, y: size.height - y - h, width: w, height: h).fill()
}
func text(_ string: String, _ x: CGFloat, baseline: CGFloat, size fontSize: CGFloat, weight: NSFont.Weight, _ fill: NSColor) {
    let font = NSFont.systemFont(ofSize: fontSize, weight: weight)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fill, .kern: -fontSize * 0.02]
    (string as NSString).draw(at: NSPoint(x: x, y: size.height - baseline + font.descender), withAttributes: attributes)
}

block(0, 0, size.width, size.height, paper)

// Буква F с пропорциями логотипа.
block(136, 112, 376, 85, ink)
block(136, 197, 85, 331, blue)
block(221, 287, 201, 85, red)

text("FastPad", 610, baseline: 312, size: 168, weight: .bold, ink)
text("Close it. Reboot. It’s all still there.", 618, baseline: 404, size: 44, weight: .regular, ink)
text("A tiny native text editor for macOS", 618, baseline: 468, size: 32, weight: .regular, color(0x6B6A66))

// Композиция в духе De Stijl по краю.
block(1464, 0, 14, 640, ink)
block(1478, 0, 122, 196, red)
block(1478, 196, 122, 14, ink)
block(1478, 476, 122, 14, ink)
block(1478, 490, 122, 150, blue)
block(610, 528, 854, 14, ink)

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Resources/hero.png"))
