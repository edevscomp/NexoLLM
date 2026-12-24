import AppKit
import Darwin

#if DEBUG || NEXO_DEV
// `NexoLLM --selftest [model.gguf]` : headless engine check with timings.
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "--selftest" {
    let path = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : Settings.shared.prefs.modelPath
    SelfTest.run(modelPath: path)
    exit(0)
}

// `NexoLLM --render-ui <dir> [light]` : renders the UI to PNG files for design review.
if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--render-ui" {
    UIRender.run(outDir: CommandLine.arguments[2], dark: !CommandLine.arguments.contains("light"))
    exit(0)
}
#endif

// Atomic single-instance lock: prevents two simultaneous launches from both loading a model or touching the log.
let instanceLockFD: Int32 = {
    let lockURL = AppPaths.support.appendingPathComponent(".instance.lock")
    let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
    if fd >= 0, flock(fd, LOCK_EX | LOCK_NB) != 0, errno == EWOULDBLOCK {
        close(fd)
        DistributedNotificationCenter.default().postNotificationName(AppDelegate.reopenNotification, object: nil,
                                                                     userInfo: nil, deliverImmediately: true)
        exit(0)
    }
    return fd
}()

// One NexoLLM at a time. A second launch (Spotlight, Finder, another copy on disk) asks the running one to show
// its window and quits right away — before it touches the log, the keyboard tap or the model.
if NSRunningApplication.runningApplications(withBundleIdentifier: Brand.bundleID)
    .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
    DistributedNotificationCenter.default().postNotificationName(AppDelegate.reopenNotification, object: nil,
                                                                 userInfo: nil, deliverImmediately: true)
    exit(0)
}

_ = instanceLockFD
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
