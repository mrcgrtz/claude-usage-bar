import AppKit
// Takes a screenshot of the whole screen with screencapture.
@MainActor func capture(_ path: String) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    task.arguments = ["-x", path]
    try? task.run()
    task.waitUntilExit()
}
