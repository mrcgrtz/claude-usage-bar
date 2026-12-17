// Draws the app icon. Run with: swift scripts/make-icon.swift
//
// It writes two files:
// - AppIcon.icns, the finished icon for macOS 14 and 15.
// - AppIcon.icon, the layers for Icon Composer. macOS 26 and later draw the background, the glass,
//   the shadows and the dark, clear and tinted variants from it. build.sh compiles it with actool.
import AppKit

let canvas: CGFloat = 1024
/// The color of the tile. The .icns has a gradient from `light` to `dark`, and the .icon has a gradient
/// that macOS makes from `base`.
let base: UInt32 = 0xC8643F
let light: UInt32 = 0xE38A63
let dark: UInt32 = 0xB5532F

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func point(_ center: NSPoint, _ radius: CGFloat, _ degrees: CGFloat) -> NSPoint {
    let radians = degrees * .pi / 180
    return NSPoint(x: center.x + radius * cos(radians), y: center.y + radius * sin(radians))
}

// MARK: Gauge

/// The parts of the gauge, so that the .icon can put them in layers of their own.
enum Part {
    case track, needle
}

/// Draws the gauge for a tile of 824 pt in the middle of the 1024 pt canvas, as in the macOS icon grid.
/// The gauge runs clockwise from 210° to -30°, and the needle shows 67%.
func drawGauge(_ parts: Set<Part>, trackAlpha: CGFloat) {
    let center = NSPoint(x: 512, y: 470)
    let radius: CGFloat = 270
    let start: CGFloat = 210
    let end: CGFloat = -30
    let value = start + (end - start) * 0.67

    if parts.contains(.track) {
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: start, endAngle: end, clockwise: true)
        track.lineWidth = 70
        track.lineCapStyle = .round
        NSColor.white.withAlphaComponent(trackAlpha).setStroke()
        track.stroke()
    }

    guard parts.contains(.needle) else { return }
    NSColor.white.setStroke()
    let fill = NSBezierPath()
    fill.appendArc(withCenter: center, radius: radius, startAngle: start, endAngle: value, clockwise: true)
    fill.lineWidth = 70
    fill.lineCapStyle = .round
    fill.stroke()

    let needle = NSBezierPath()
    needle.move(to: center)
    needle.line(to: point(center, radius - 90, value))
    needle.lineWidth = 44
    needle.lineCapStyle = .round
    needle.stroke()

    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - 52, y: center.y - 52, width: 104, height: 104)).fill()
}

// MARK: .icns

/// The finished icon: the tile with its shadow and gradient, and the gauge.
func drawIcon() {
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.3)
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.shadowBlurRadius = 20
    shadow.set()
    color(base).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(starting: color(light), ending: color(dark))!.draw(in: shape, angle: -90)
    drawGauge([.track, .needle], trackAlpha: 0.3)
}

func png(size: Int, _ draw: () -> Void) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.cgContext.scaleBy(x: CGFloat(size) / canvas, y: CGFloat(size) / canvas)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for size in [16, 32, 128, 256, 512] {
    try png(size: size, drawIcon).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(size: size * 2, drawIcon).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Wrote AppIcon.icns" : "iconutil failed")

// MARK: .icon

/// In Icon Composer the tile fills the whole canvas, so the gauge grows from the 824 pt tile to 1024 pt.
func layer(_ parts: Set<Part>) -> Data {
    png(size: 1024) {
        let scale = canvas / 824
        let context = NSGraphicsContext.current!.cgContext
        context.translateBy(x: 512, y: 512)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -512, y: -512)
        // The track is white in its layer. The layer itself is translucent, in icon.json.
        drawGauge(parts, trackAlpha: 1)
    }
}

func srgb(_ hex: UInt32) -> String {
    let parts = [16, 8, 0].map { String(format: "%.5f", Double((hex >> UInt32($0)) & 0xFF) / 255) }
    return "srgb:" + parts.joined(separator: ",") + ",1.00000"
}

let icon = URL(fileURLWithPath: "AppIcon.icon")
let assets = icon.appendingPathComponent("Assets")
try? FileManager.default.removeItem(at: icon)
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
try layer([.needle]).write(to: assets.appendingPathComponent("Needle.png"))
try layer([.track]).write(to: assets.appendingPathComponent("Track.png"))

// The first layer is on top. The needle is glass, the track is a translucent white behind it.
let json = """
    {
      "fill" : {
        "automatic-gradient" : "\(srgb(base))"
      },
      "groups" : [
        {
          "layers" : [
            {
              "glass" : true,
              "image-name" : "Needle.png",
              "name" : "Needle"
            },
            {
              "glass" : false,
              "image-name" : "Track.png",
              "name" : "Track",
              "opacity" : 0.35
            }
          ],
          "shadow" : {
            "kind" : "neutral",
            "opacity" : 0.5
          },
          "translucency" : {
            "enabled" : true,
            "value" : 0.5
          }
        }
      ],
      "supported-platforms" : {
        "squares" : [
          "macOS"
        ]
      }
    }

    """
try json.write(to: icon.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)
print("Wrote AppIcon.icon")
