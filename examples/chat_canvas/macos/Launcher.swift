import AppKit

// Stay out of the Dock. The real Red Leader viewer owns its window and icon.
struct Settings: Decodable {
    let checkout: String
    let environment: [String: String]
    let log: String
}

func activateViewer() -> Bool {
    let viewers = NSRunningApplication.runningApplications(withBundleIdentifier: "dev.rustyruby.canvas-spike")
    guard let viewer = viewers.first(where: { !$0.isTerminated && $0.bundleURL?.lastPathComponent == "Red Leader.app" })
        else { return false }
    viewer.unhide()
    viewer.activate(options: [.activateAllWindows])
    return true
}

func openLog(_ path: String) throws -> FileHandle {
    let file = URL(fileURLWithPath: path)
    let manager = FileManager.default
    try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    if !manager.fileExists(atPath: path) {
        manager.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
    }
    let output = try FileHandle(forWritingTo: file)
    output.seekToEndOfFile()
    return output
}

func environment(_ settings: Settings) -> [String: String] {
    var env = ProcessInfo.processInfo.environment
    for key in ["CANVAS_SMOKE", "RUSTYCANVAS_PROJECT", "BUNDLE_GEMFILE", "RUBYOPT", "RUBYLIB"] {
        env.removeValue(forKey: key)
    }
    env.merge(settings.environment) { _, installed in installed }
    env["REDLEADER_SPOTLIGHT"] = "1"
    env["LC_ALL"] = "en_US.UTF-8"
    return env
}

func start(_ settings: Settings) throws -> Process {
    let process = Process()
    let root = URL(fileURLWithPath: settings.checkout, isDirectory: true)
    process.currentDirectoryURL = root
    process.executableURL = root.appendingPathComponent("bin/redleader")
    process.environment = environment(settings)
    let output = try openLog(settings.log)
    process.standardError = output
    process.standardOutput = output
    process.standardInput = FileHandle.nullDevice
    try process.run()
    return process
}

func awaitViewer(_ process: Process) throws {
    while process.isRunning {
        Thread.sleep(forTimeInterval: 0.2)
        if activateViewer() { return }
    }
    if process.terminationStatus != 0 { throw CocoaError(.executableLoad) }
}

if !activateViewer() {
    var log: URL?
    do {
        let file = Bundle.main.resourceURL!.appendingPathComponent("launch.json")
        let settings = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: file))
        log = URL(fileURLWithPath: settings.log)
        try awaitViewer(start(settings))
    } catch {
        let alert = NSAlert()
        alert.messageText = "Red Leader could not start"
        alert.informativeText = "Run bin/redleader install in your checkout to check dependencies and refresh the launcher."
        alert.addButton(withTitle: "OK")
        if log != nil { alert.addButton(withTitle: "Show log") }
        if alert.runModal() == .alertSecondButtonReturn, let file = log { NSWorkspace.shared.open(file) }
    }
}
