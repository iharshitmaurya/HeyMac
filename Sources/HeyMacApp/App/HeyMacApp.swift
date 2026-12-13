import AppKit
import SwiftUI
import HeyMacEngine

@main
struct HeyMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private static var instanceLock: InstanceLock?
    private let model: AppModel

    init() {
        if CommandLine.arguments.contains("--self-check") {
            let problems = SelfCheck.run()
            for problem in problems { FileHandle.standardError.write(Data("self-check: \(problem)\n".utf8)) }
            print(problems.isEmpty ? "self-check passed" : "self-check failed (\(problems.count) problems)")
            exit(problems.isEmpty ? 0 : 1)
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--render-ui") {
            // QA harness: render the real screens to PNG with sample state, then exit. Runs before
            // the single-instance guard and before anything touches AppModel.shared.
            guard CommandLine.arguments.count > flag + 1 else {
                FileHandle.standardError.write(Data("usage: HeyMac --render-ui <outputDir>\n".utf8))
                exit(2)
            }
            let dir = CommandLine.arguments[flag + 1]
            MainActor.assumeIsolated { UISnapshot.run(outputDir: dir) }
        }
        // A copy sitting in the Trash (the launch agent can still point at it) must not come back to life.
        if Bundle.main.bundleURL.path.contains("/.Trash/") {
            AppLockAgent.unregister()
            exit(0)
        }
        // Launch Services can report an empty process list to both login launches.
        // Hold the lock through termination, before starting any shared services.
        do {
            Self.instanceLock = try InstanceLock(directory: HeyMacRuntime.defaultSupportDirectory)
            // Keep launchd retrying while a login item owns the lock, so it can
            // take over after a crash. A normal quit cancels that retry job.
            guard Self.instanceLock != nil else { exit(1) }
        } catch {
            AppLog.shared.write("Cannot acquire Hey Mac instance lock: \(error)")
            exit(1)
        }
        model = AppModel.shared
        AppUpdater.shared.start()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Image(systemName: model.menuIconName)
        }
        .menuBarExtraStyle(.window)
    }
}
