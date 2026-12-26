import Foundation

public enum EngineEvent: Equatable, Sendable {
    /// Locked, but whoever locked it may still be looking. Log only: nothing is shown.
    case lockScreenWaitingForDeparture
    /// The next matching face will unlock. Log only: nothing is shown.
    case lockScreenArmed
    /// Fired for each scan, right as the camera turns on to look for a face —
    /// the earliest moment a "we're checking" indicator can honestly appear.
    case lockScreenScanning
    case lockScreenUnlocked(summary: String)
    case lockScreenPasswordRejected
    case lockScreenNoMatch(details: String)
    case lockScreenNoFace(details: String)
    /// A scan that began with `lockScreenScanning` ended without an unlock result — the indicator must close.
    case lockScreenScanEnded
    case lockScreenProblem(String)

    public var logText: String {
        switch self {
        case .lockScreenWaitingForDeparture: return "lock screen: waiting for the face to leave"
        case .lockScreenArmed: return "lock screen: armed"
        case .lockScreenScanning: return "lock screen: scanning"
        case .lockScreenUnlocked(let summary): return "lock screen: unlocked (\(summary))"
        case .lockScreenPasswordRejected: return "lock screen: typed password was rejected; auto-typing disabled until it is saved again"
        case .lockScreenNoMatch(let details): return "lock screen: no matching face (\(details))"
        case .lockScreenNoFace(let details): return "lock screen: no face seen (\(details))"
        case .lockScreenScanEnded: return "lock screen: scan ended without unlocking"
        case .lockScreenProblem(let reason): return "lock screen: \(reason)"
        }
    }
}

public enum StoredItems {
    public static let loginPassword = "login-password"
    public static let faceCentroid = "face-centroid"
}
