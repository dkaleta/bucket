import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusMenu: StatusMenu?
    let controller = Controller()
    func applicationDidFinishLaunching(_ notification: Notification) {
        log("\(appName) \(appVersion) starting; speaker=\(Config.speakerHostOverride ?? "auto (Bonjour)") range=\(Config.minSpeakerVolume)-\(Config.maxSpeakerVolume)")
        if Config.speakerHostOverride == nil { SpeakerDiscovery.shared.start() }   // main thread: needs the run loop
        controller.resumeVolumeControl()
        statusMenu = StatusMenu(controller: controller)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        controller.releaseVolumeControl { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}

// Opening the installed app from Finder after Quit should resume the same supervised job.
if !CommandLine.arguments.contains("--launch-agent"),
   Bundle.main.bundlePath == "/Applications/damian/\(appSlug).app" {
    let startAgent = Process()
    startAgent.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    startAgent.arguments = ["kickstart", "gui/\(getuid())/\(suiteName)"]
    if (try? startAgent.run()) != nil {
        startAgent.waitUntilExit()
        if startAgent.terminationStatus == 0 { exit(EXIT_SUCCESS) }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon (also LSUIElement in Info.plist)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
