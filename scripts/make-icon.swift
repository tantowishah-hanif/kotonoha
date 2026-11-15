// Draws the app icon (the Japanese dictionary SF Symbol on a rounded square) and writes Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift   (needs only Command Line Tools; re-run after changing the design)
import AppKit

let root = URL(filePath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appending(path: "Kotonoha-\(UUID()).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

func render(_ pixels: Int) -> Data {
  let size = CGFloat(pixels)
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  // Apple's macOS icon grid: an 824/1024 body with ~22% corner radius, leaving room for the shadow.
  let inset = size * 100 / 1024
  let body = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
  let shape = NSBezierPath(
    roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)
  let shadow = NSShadow()
  shadow.shadowColor = .black.withAlphaComponent(0.3)
  shadow.shadowBlurRadius = size * 0.02
  shadow.shadowOffset = NSSize(width: 0, height: -size * 0.01)
  shadow.set()
  NSGradient(
    starting: NSColor(red: 0.93, green: 0.36, blue: 0.29, alpha: 1),
    ending: NSColor(red: 0.70, green: 0.13, blue: 0.20, alpha: 1))!
    .draw(in: shape, angle: -90)
  NSShadow().set()
  let config = NSImage.SymbolConfiguration(pointSize: body.width * 0.5, weight: .medium)
    .applying(.init(paletteColors: [.white]))
  if let symbol = NSImage(systemSymbolName: "character.book.closed.ja", accessibilityDescription: nil)?
    .withSymbolConfiguration(config)
  {
    let s = symbol.size
    symbol.draw(in: NSRect(x: body.midX - s.width / 2, y: body.midY - s.height / 2, width: s.width, height: s.height))
  }
  NSGraphicsContext.restoreGraphicsState()
  return rep.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
  try render(points).write(to: iconset.appending(path: "icon_\(points)x\(points).png"))
  try render(points * 2).write(to: iconset.appending(path: "icon_\(points)x\(points)@2x.png"))
}
let output = root.appending(path: "Resources/AppIcon.icns")
let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
try render(1024).write(to: FileManager.default.temporaryDirectory.appending(path: "kotonoha-icon-preview.png"))
print(iconutil.terminationStatus == 0 ? "Wrote \(output.path)" : "iconutil failed")
