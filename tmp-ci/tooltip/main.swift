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
func mouse(_ type: NSEvent.EventType, _ point: NSPoint) {
    let event = NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
    )!
    window.sendEvent(event)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
    let height = window.contentView!.bounds.height
    let start = NSPoint(x: 300, y: height - 150)
    mouse(.leftMouseDown, start)
    mouse(.leftMouseDragged, NSPoint(x: 360, y: height - 150))
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
        capture(CommandLine.arguments[1])
        exit(0)
    }
}
app.run()
