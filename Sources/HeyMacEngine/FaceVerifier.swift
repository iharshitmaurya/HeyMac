import CoreGraphics
import Foundation
import HeyMacCore

public struct VerificationOutcome: Equatable, Sendable {
    public var matched = false
    public var framesEvaluated = 0
    public var framesWithoutFace = 0
    public var bestSimilarity: Float = -1
    public var bestLiveness: Float = 0
    public var failure: String?
    public var mismatched = false
    public var wrongFaceFrames = 0
    public var longestWrongStreak = 0
    public var matchThreshold: Float = 0

    public init() {}

    public var debugSummary: String {
        String(format: "faceFrames=%d noFaceFrames=%d wrongFaceFrames=%d longestWrongStreak=%d/%d bestSimilarity=%.3f threshold=%.2f bestLiveness=%.3f",
               framesEvaluated, framesWithoutFace, wrongFaceFrames, longestWrongStreak, FaceVerifier.mismatchFrames,
               bestSimilarity, matchThreshold, bestLiveness)
    }

    public var summary: String {
        if let failure { return "FAIL (\(failure))" }
        let scores = String(format: "frames=%d noFace=%d bestSimilarity=%.3f bestLiveness=%.3f",
                            framesEvaluated, framesWithoutFace, bestSimilarity, bestLiveness)
        return (matched ? "OK " : "FAIL ") + scores
    }
}

public protocol FaceMatching: AnyObject {
    func run(timeout: TimeInterval, requiredConsecutive: Int, waitForTurn: TimeInterval,
             keepGoing: () -> Bool) -> VerificationOutcome

    /// Reports whether each camera frame contains a face, without identifying anyone, until
    /// `onFrame` returns false, `keepGoing` does, or `duration` has passed since the first
    /// frame. Frame times are system uptime. Returns why the camera couldn't be watched, or nil.
    func watch(duration: TimeInterval, keepGoing: () -> Bool,
               onFrame: (FaceSighting, TimeInterval) -> Bool) -> String?
}

/// Runs a bounded verification window over live camera frames. A match needs
/// `requiredConsecutive` consecutive frames that are both live and above the similarity
/// threshold, so one lucky frame can't unlock. `sessionLock` is shared by everything that
/// uses the camera, so only one window or enrollment runs at a time.
public final class FaceVerifier: FaceMatching, @unchecked Sendable {
    private let camera: FrameSource
    private let pipeline: VerificationPipeline
    private let sessionLock: NSLock
    static let mismatchFrames = 6
    /// How long a watch waits for the camera's first frame before giving up on it.
    var firstFrameTimeout: TimeInterval = 3

    public init(camera: FrameSource, pipeline: VerificationPipeline, sessionLock: NSLock = NSLock()) {
        self.camera = camera
        self.pipeline = pipeline
        self.sessionLock = sessionLock
    }

    public func run(
        timeout: TimeInterval, requiredConsecutive: Int = 2, waitForTurn: TimeInterval = 0,
        keepGoing: () -> Bool = { true }
    ) -> VerificationOutcome {
        var outcome = VerificationOutcome()
        guard sessionLock.lock(before: Date().addingTimeInterval(waitForTurn)) else {
            outcome.failure = "camera busy with another verification"
            return outcome
        }
        defer { sessionLock.unlock() }

        // Load the enrollment before touching the camera: no enrollment or no key access
        // fails instantly, without flashing the camera light.
        let centroid: FaceEmbedding
        do {
            centroid = try pipeline.loadEnrolledCentroid()
        } catch {
            outcome.failure = Self.enrollmentFailure(error)
            return outcome
        }

        let deadline = Date().addingTimeInterval(timeout)
        do {
            try camera.start()
        } catch {
            outcome.failure = "camera unavailable: \(error)"
            return outcome
        }
        defer { camera.stop() }

        var lastSequence = 0
        outcome.matchThreshold = pipeline.config.matchThreshold
        var consecutive = 0
        var wrongStreak = 0
        while Date() < deadline, keepGoing() {
            guard let frame = camera.frame(newerThan: lastSequence) else {
                Thread.sleep(forTimeInterval: 0.03)
                continue
            }
            lastSequence = frame.sequence
            do {
                let evaluation = try pipeline.evaluate(image: frame.image, against: centroid)
                outcome.framesEvaluated += 1
                outcome.bestSimilarity = max(outcome.bestSimilarity, evaluation.similarity)
                outcome.bestLiveness = max(outcome.bestLiveness, evaluation.liveness)
                consecutive = evaluation.accepted ? consecutive + 1 : 0
                wrongStreak = evaluation.isMatch ? 0 : wrongStreak + 1
                if !evaluation.isMatch { outcome.wrongFaceFrames += 1 }
                outcome.longestWrongStreak = max(outcome.longestWrongStreak, wrongStreak)
                if consecutive >= requiredConsecutive {
                    outcome.matched = true
                    return outcome
                }
                if wrongStreak >= Self.mismatchFrames {
                    outcome.mismatched = true
                    return outcome
                }
            } catch {
                outcome.framesWithoutFace += 1
                consecutive = 0
                wrongStreak = 0
            }
        }
        return outcome
    }

    public func watch(
        duration: TimeInterval, keepGoing: () -> Bool, onFrame: (FaceSighting, TimeInterval) -> Bool
    ) -> String? {
        guard sessionLock.try() else { return "camera busy with another verification" }
        defer { sessionLock.unlock() }

        // As in `run`: don't light the camera for a face that could never be matched.
        do {
            _ = try pipeline.loadEnrolledCentroid()
        } catch {
            return Self.enrollmentFailure(error)
        }

        do {
            try camera.start()
        } catch {
            return "camera unavailable: \(error)"
        }
        defer { camera.stop() }

        var lastSequence = 0
        var sawFrame = false
        var deadline = ProcessInfo.processInfo.systemUptime + firstFrameTimeout
        while ProcessInfo.processInfo.systemUptime < deadline, keepGoing() {
            guard let frame = camera.frame(newerThan: lastSequence) else {
                Thread.sleep(forTimeInterval: 0.03)
                continue
            }
            let now = ProcessInfo.processInfo.systemUptime
            lastSequence = frame.sequence
            if !sawFrame {
                sawFrame = true
                deadline = now + duration
            }
            // This can run for a while on a thread that never drains its own pool.
            let sighting = autoreleasepool { () -> FaceSighting in
                guard let hasFace = try? pipeline.containsFace(in: frame.image) else { return .unreadable }
                return hasFace ? .face : .noFace
            }
            guard onFrame(sighting, now) else { return nil }
        }
        return sawFrame || !keepGoing() ? nil : "camera delivered no frames"
    }

    private static func enrollmentFailure(_ error: Error) -> String {
        switch error {
        case KeychainKeyProviderError.interactionRequired:
            return "keychain access needs approval: open Hey Mac and run the face test"
        case SecureStoreError.notFound:
            return "not enrolled"
        default:
            return "enrollment unavailable: \(error)"
        }
    }
}
