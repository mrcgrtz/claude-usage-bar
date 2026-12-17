import AppKit
// Starts the real app, opens its menu with a click on the status item, and takes a screenshot.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
func find(_ view: NSView?) -> NSStatusBarButton? {
    guard let view else { return nil }
    if let button = view as? NSStatusBarButton { return button }
    for sub in view.subviews { if let found = find(sub) { return found } }
    return nil
}
DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
    let timer = Timer(timeInterval: 2, repeats: false) { _ in
        MainActor.assumeIsolated {
            capture(CommandLine.arguments[1])
            exit(0)
        }
    }
    RunLoop.main.add(timer, forMode: .common)
    let button = app.windows.lazy.compactMap { find($0.contentView) }.first
    print("status button:", button as Any)
    button?.performClick(nil)
}
app.run()
