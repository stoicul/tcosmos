import AppKit
import Foundation

// Run CLI diagnostic probe if `--doctor` or `--shells` is passed.
let args = CommandLine.arguments
if args.contains("--doctor") {
    let info = ShellDiscoveryService.currentUserInfo()
    let profiles = ShellDiscoveryService.discoverBuiltinProfiles()
    print("tCosmos macOS Doctor")
    print("  User:   \(info.username) (\(info.homeDirectory))")
    print("  Shell:  \(info.loginShell)")
    print("  OS:     \(ProcessInfo.processInfo.operatingSystemVersionString)")
    print("  Profiles:")
    for p in profiles {
        print("    - \(p.name) [\(p.available ? "available" : "missing")] \(p.executablePath)")
    }
    exit(0)
}

if args.contains("--shells") {
    for p in ShellDiscoveryService.discoverBuiltinProfiles() {
        print("\(p.id)\t\(p.available ? "available" : "missing")\t\(p.executablePath)")
    }
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.run()
    }
}
