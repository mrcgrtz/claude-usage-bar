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
// A test outside of a chart: text on glass, and text on material.
@available(macOS 26, *)
struct GlassTest: View {
    var body: some View {
        HStack(spacing: 20) {
            Text("Glass 42%").padding(8).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 8))
            Text("Material 42%").padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        }
        .padding(30)
        .background(LinearGradient(colors: [.blue, .orange], startPoint: .leading, endPoint: .trailing))
    }
}
if #available(macOS 26, *) {
    let test = NSWindow(contentViewController: NSHostingController(rootView: GlassTest()))
    test.setFrameTopLeftPoint(NSPoint(x: 660, y: 700))
    test.orderFront(nil)
}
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
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        capture(CommandLine.arguments[1].replacingOccurrences(of: ".png", with: "-1s.png"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            capture(CommandLine.arguments[1])
            exit(0)
        }
    }
}
app.run()
