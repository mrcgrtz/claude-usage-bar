import AppKit
import SwiftUI
// Opens the History window with sample data, drags across the first chart and takes a screenshot.
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let now = Date()
var samples: [HistoryStore.Sample] = []
for step in stride(from: 7 * 24 * 4, through: 0, by: -1) {
    let hours = Double(step) / 4
    samples.append(HistoryStore.Sample(
        date: now.addingTimeInterval(-hours * 3600),
        percents: ["session": (sin(hours / 6) * 0.5 + 0.5) * 85, "weekly_all": (672 - Double(step)) / 672 * 62]
    ))
}
let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("history.json")
try! JSONEncoder().encode(samples).write(to: file)
let window = HistoryWindow.make(store: HistoryStore(file: file))
window.center()
window.makeKeyAndOrderFront(nil)
app.activate()
DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
    app.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    window.setFrameTopLeftPoint(NSPoint(x: 40, y: NSScreen.screens[0].visibleFrame.maxY - 20))
    let screenHeight = NSScreen.screens[0].frame.height
    let height = window.contentView!.bounds.height
    // Real mouse events, so that the chart sees the pointer hover over it.
    for step in 0...10 {
        let local = NSPoint(x: 250 + CGFloat(step) * 10, y: height - 140)
        let screen = window.convertPoint(toScreen: local)
        let point = CGPoint(x: screen.x, y: screenHeight - screen.y)
        CGWarpMouseCursorPosition(point)
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        usleep(50_000)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
        capture(CommandLine.arguments[1])
        exit(0)
    }
}
app.run()
