import Testing
import CoreGraphics
import CryptoKit
import Foundation
import HeyMacCore
@testable import HeyMacEngine

private final class FakeFrames: FrameSource {
    var delivers = true
    private(set) var started = 0
    private(set) var stopped = 0
    private var sequence = 0

    func start() throws { started += 1 }
    func stop() { stopped += 1 }
    func frame(newerThan sequence: Int) -> (image: CGImage, sequence: Int)? {
        guard delivers else { return nil }
        self.sequence += 1
        return (makeTestImage(), self.sequence)
    }
}

private final class FakeDetector: FaceDetecting {
    struct Failure: Error {}
    var results: [Bool?] = []
    func detectLargestFace(in image: CGImage) throws -> DetectedFace { throw FaceEmbedderError.noFaceDetected }
    func containsFace(in image: CGImage) throws -> Bool {
        guard let result = results.isEmpty ? nil : results.removeFirst() else { throw Failure() }
        return result
    }
}

private struct UnusedModels: FaceEmbedding_Provider, LivenessChecking {
    func embedding(for face: DetectedFace, in frame: RGBAImage) throws -> FaceEmbedding { throw FaceEmbedderError.inferenceFailed }
    func liveness(for face: DetectedFace, in frame: RGBAImage) throws -> LivenessResult { throw FaceEmbedderError.inferenceFailed }
}

private struct FixedKeyProvider: SymmetricKeyProviding {
    let key = SymmetricKey(size: .bits256)
    func fetchOrCreateKey() throws -> SymmetricKey { key }
}

private func makeVerifier(
    _ frames: FakeFrames, _ detector: FakeDetector = FakeDetector(), lock: NSLock = NSLock(), enrolled: Bool = true
) throws -> FaceVerifier {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heymac-tests-\(UUID().uuidString)")
    let store = SecureStore(keyProvider: FixedKeyProvider(), directory: directory)
    let pipeline = VerificationPipeline(detector: detector, embedder: UnusedModels(), classifier: UnusedModels(), store: store)
    if enrolled { try pipeline.saveEnrollment([FaceEmbedding(vector: [1, 0, 0])]) }
    return FaceVerifier(camera: frames, pipeline: pipeline, sessionLock: lock)
}

@Test func watchingTellsAnEmptyFrameFromADetectorError() throws {
    let frames = FakeFrames(), detector = FakeDetector(), lock = NSLock()
    detector.results = [true, false, nil]
    let verifier = try makeVerifier(frames, detector, lock: lock)
    var seen: [FaceSighting] = []
    let failure = verifier.watch(duration: 5, keepGoing: { true }, onFrame: { sighting, _ in
        seen.append(sighting)
        return seen.count < 3
    })
    #expect(failure == nil)
    #expect(seen == [.face, .noFace, .unreadable])
    #expect(frames.stopped == 1)
    #expect(lock.try())
}

@Test func aBusyCameraIsLeftAlone() throws {
    let frames = FakeFrames(), lock = NSLock()
    let verifier = try makeVerifier(frames, lock: lock)
    lock.lock()
    #expect(verifier.watch(duration: 5, keepGoing: { true }, onFrame: { _, _ in true }) != nil)
    #expect(frames.started == 0)
}

@Test func watchingWithoutAnEnrollmentKeepsTheCameraOff() throws {
    let frames = FakeFrames()
    let verifier = try makeVerifier(frames, enrolled: false)
    #expect(verifier.watch(duration: 5, keepGoing: { true }, onFrame: { _, _ in true }) == "not enrolled")
    #expect(frames.started == 0)
}

@Test func aSilentCameraIsAFailureNotAnAbsence() throws {
    let frames = FakeFrames()
    frames.delivers = false
    let verifier = try makeVerifier(frames)
    verifier.firstFrameTimeout = 0.1
    var frameCount = 0
    let failure = verifier.watch(duration: 5, keepGoing: { true }, onFrame: { _, _ in frameCount += 1; return true })
    #expect(failure == "camera delivered no frames")
    #expect(frameCount == 0)
    #expect(frames.stopped == 1)
}
