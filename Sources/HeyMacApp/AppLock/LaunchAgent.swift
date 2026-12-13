import HeyMacEngine
import ServiceManagement

/// A per-user launch agent with KeepAlive, so a crash or `kill` restarts Hey Mac (and
/// every locked app relocks, since sessions live in memory). An authorized quit exits with
/// status 0, which the plist's `SuccessfulExit = false` treats as "don't restart".
enum AppLockAgent {
    private static var service: SMAppService { .agent(plistName: "com.heymac.app.agent.plist") }

    static var statusText: String {
        if AppModel.uiSnapshotMode { return "Relaunch protection is active" } // --render-ui: no SMAppService query
        return switch service.status {
        case .enabled: "Relaunch protection is active"
        case .requiresApproval: "Relaunch protection needs approval in System Settings > Login Items"
        case .notRegistered: "Relaunch protection is not registered"
        case .notFound: "Relaunch protection is unavailable in this build"
        @unknown default: "Relaunch protection status unknown"
        }
    }

    static func register() {
        guard service.status != .enabled else { return }
        do { try service.register() } catch { AppLog.shared.write("App Lock agent register failed: \(error)") }
    }

    // Only the agent's own successful exit stops launchd retries. If the
    // login item won, cancel the retrying job before releasing the lock.
    // AppModel registers it again on the next launch with App Lock enabled.
    static func shouldUnregisterOnQuit(appLockEnabled: Bool, arguments: [String]) -> Bool {
        !appLockEnabled || !arguments.contains("--app-lock-agent")
    }

    static func unregister() {
        guard service.status == .enabled || service.status == .requiresApproval else { return }
        do { try service.unregister() } catch { AppLog.shared.write("App Lock agent unregister failed: \(error)") }
    }
}
