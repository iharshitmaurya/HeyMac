import Foundation

/// What one camera frame says about whether anyone is there. No identity is involved.
public enum FaceSighting: Equatable, Sendable {
    case face
    case noFace
    /// The detector failed on this frame, so it says nothing either way.
    case unreadable
}

/// Decides when a face has really gone: only an unbroken run of no-face frames counts, so
/// a blink, one missed detection, a detector error or a stalled camera starts it over.
struct AbsenceTracker {
    static let requiredAbsence: TimeInterval = 1.5
    static let maxFrameGap: TimeInterval = 0.5

    private var absentSince: TimeInterval?
    private var lastFrame: TimeInterval?

    /// Feeds one frame; true once the absence has lasted long enough.
    mutating func observe(_ sighting: FaceSighting, at time: TimeInterval) -> Bool {
        if let lastFrame, time - lastFrame > Self.maxFrameGap { absentSince = nil }
        lastFrame = time
        guard sighting == .noFace else {
            absentSince = nil
            return false
        }
        let since = absentSince ?? time
        absentSince = since
        return time - since >= Self.requiredAbsence
    }
}
