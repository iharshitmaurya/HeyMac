import Testing
import Foundation
import HeyMacCore
@testable import HeyMacEngine

/// A locked Mac on a fake clock: `system.camera` says who is there and when.
private final class Rig {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    let recorder = EventRecorder()
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let typist: FakeTypist
    let unlocker: LockScreenUnlocker

    init(unlocks: Bool = true) {
        matcher.outcome = matchedOutcome()
        matcher.system = system
        typist = FakeTypist(system: system, unlocks: unlocks)
        unlocker = LockScreenUnlocker(
            matcher: matcher, typist: typist, settings: settings,
            environment: system.environment(), onEvent: { [recorder] in recorder.record($0) }
        )
    }

    /// Polls like the real loop until the fake clock reaches `time`.
    func run(until time: TimeInterval) {
        while system.now < time {
            unlocker.tick()
            system.now += LockScreenUnlocker.pollInterval
        }
    }

    func faceAbsent(during range: Range<TimeInterval>) {
        system.camera = { .frame(range.contains($0) ? .noFace : .face) }
    }
}

// MARK: - Waiting for departure

@Test func lookingAtTheScreenAfterLockingNeverUnlocksIt() {
    let rig = Rig()
    rig.run(until: 120)
    #expect(rig.matcher.callCount == 0)
    #expect(rig.typist.typed.isEmpty)
    #expect(rig.system.passwordLoads == 0)
    #expect(rig.recorder.events == [.lockScreenWaitingForDeparture])
}

@Test func leavingAndComingBackUnlocks() {
    let rig = Rig()
    rig.faceAbsent(during: 5..<20)
    rig.run(until: 19)
    #expect(rig.recorder.events == [.lockScreenWaitingForDeparture, .lockScreenArmed])
    #expect(rig.matcher.callCount == 0)

    rig.run(until: 22)
    #expect(rig.typist.typed == ["hunter2"])
    #expect(rig.recorder.events == [
        .lockScreenWaitingForDeparture, .lockScreenArmed, .lockScreenScanning,
        .lockScreenUnlocked(summary: matchedOutcome().summary),
    ])
}

@Test func aBriefAbsenceDoesNotArm() {
    let rig = Rig()
    rig.system.camera = { .frame($0.truncatingRemainder(dividingBy: 3) < 1.2 ? .noFace : .face) }
    rig.run(until: 90)
    #expect(rig.recorder.events == [.lockScreenWaitingForDeparture])
    #expect(rig.typist.typed.isEmpty)
}

@Test func leavingAfterTheSteadyWatchStillArms() {
    let rig = Rig()
    rig.faceAbsent(during: 60..<80)
    rig.run(until: 68)
    #expect(rig.recorder.events == [.lockScreenWaitingForDeparture, .lockScreenArmed])
}

@Test func theCameraBacksOffWhileTheFaceStays() {
    let rig = Rig()
    rig.run(until: 60)
    #expect(rig.matcher.watches.first == 0)
    #expect(rig.matcher.watches[1] >= LockScreenUnlocker.steadyWatchWindow + LockScreenUnlocker.departureLookPause)
    #expect(rig.matcher.watches.count <= 10)
}

@Test(arguments: [FakeSystem.CameraState.unavailable, .noFrame, .frame(.unreadable)])
func aCameraThatSeesNothingUsefulDoesNotArm(camera: FakeSystem.CameraState) {
    let rig = Rig()
    rig.system.camera = { _ in camera }
    rig.run(until: 60)
    #expect(!rig.recorder.events.contains(.lockScreenArmed))
    #expect(rig.matcher.callCount == 0)
    #expect(rig.typist.typed.isEmpty)
}

@Test func anUnavailableCameraIsReportedOnce() {
    let rig = Rig()
    rig.system.camera = { _ in .unavailable }
    rig.run(until: 10)
    #expect(rig.recorder.events == [.lockScreenWaitingForDeparture, .lockScreenProblem("camera unavailable")])
}

@Test func absenceMustBeUnbroken() {
    func arms(_ frames: [(FaceSighting, TimeInterval)]) -> Bool {
        var tracker = AbsenceTracker()
        return frames.reduce(false) { tracker.observe($1.0, at: $1.1) || $0 }
    }
    let steps = stride(from: 0.0, through: 2.0, by: 0.1)
    #expect(arms(steps.map { (.noFace, $0) }))
    #expect(!arms(steps.map { ($0 == 1.0 ? .face : .noFace, $0) }))
    #expect(!arms(steps.map { ($0 == 1.0 ? .unreadable : .noFace, $0) }))
    // Two empty frames around a stall say nothing about what happened in between.
    #expect(!arms([(.noFace, 0), (.noFace, 5)]))
}

// MARK: - Sleep

@Test func displaySleepArmsAndWakingScansRightAway() {
    let rig = Rig()
    #expect(rig.unlocker.tick() == .waitingForDeparture)
    rig.system.displayAwake = false
    #expect(rig.unlocker.tick() == .displayAsleep)
    #expect(rig.unlocker.tick() == .displayAsleep)
    rig.system.displayAwake = true
    #expect(rig.unlocker.tick() == .unlocked)
    #expect(rig.recorder.events.filter { $0 == .lockScreenArmed }.count == 1)
}

@Test func systemSleepBeforeTheLockWasSeenStartsArmed() {
    let rig = Rig()
    rig.system.locked = false
    #expect(rig.unlocker.tick() == .notLocked)
    rig.system.systemSleepTime += 600
    rig.system.locked = true
    #expect(rig.unlocker.tick() == .unlocked)
}

@Test(arguments: [false, nil] as [Bool?])
func aLockThatAppearsJustAfterWakeStartsArmed(stateAfterWake: Bool?) {
    let rig = Rig()
    rig.system.locked = false
    rig.unlocker.tick()
    rig.system.systemSleepTime += 600
    rig.system.locked = stateAfterWake
    for _ in 0..<4 { #expect(rig.unlocker.tick() == .notLocked) }
    rig.system.locked = true
    #expect(rig.unlocker.tick() == .unlocked)
}

@Test func lockingLongAfterWakeWaitsForDeparture() {
    let rig = Rig()
    rig.system.locked = false
    rig.unlocker.tick()
    rig.system.systemSleepTime += 600
    for _ in 0...LockScreenUnlocker.wakeGraceTicks { rig.unlocker.tick() }
    rig.system.locked = true
    #expect(rig.unlocker.tick() == .waitingForDeparture)
}

@Test func aDisplayAsleepJustBeforeTheLockStartsArmed() {
    let rig = Rig()
    rig.system.locked = false
    rig.system.displayAwake = false
    rig.unlocker.tick()
    rig.system.displayAwake = true
    rig.system.locked = true
    #expect(rig.unlocker.tick() == .unlocked)
}

@Test func systemSleepWhileWatchingStopsTheWatchAndArms() {
    let rig = Rig()
    rig.system.camera = { time in
        if time > 3, rig.system.systemSleepTime == 0 { rig.system.systemSleepTime = 600 }
        return .frame(.face)
    }
    #expect(rig.unlocker.tick() == .waitingForDeparture)
    #expect(rig.system.now < 4)
    #expect(rig.unlocker.tick() == .unlocked)
}

@Test func clockJitterDoesNotArm() {
    let rig = Rig()
    rig.system.locked = false
    rig.unlocker.tick()
    rig.system.systemSleepTime += 0.01
    rig.system.locked = true
    #expect(rig.unlocker.tick() == .waitingForDeparture)
}

// MARK: - Waiting for the return

@Test func anEmptyChairDoesNotUseUpTheScans() {
    let rig = Rig()
    rig.faceAbsent(during: 2..<300)
    rig.run(until: 299)
    #expect(rig.matcher.callCount == 0)
    #expect(rig.system.passwordLoads == 0)
    #expect(rig.recorder.events == [.lockScreenWaitingForDeparture, .lockScreenArmed])

    rig.run(until: 302)
    #expect(rig.typist.typed.count == 1)
}

@Test func aPasserByLeavesARetryForTheUser() {
    let rig = Rig()
    rig.matcher.outcome = VerificationOutcome()
    rig.system.camera = { .frame((2..<20).contains($0) || (22..<60).contains($0) ? .noFace : .face) }
    rig.run(until: 59)
    #expect(rig.matcher.callCount == 1)
    rig.matcher.outcome = matchedOutcome()
    rig.run(until: 62)
    #expect(rig.typist.typed.count == 1)
}

@Test func theRetryLimitHoldsAfterArmingByAbsence() {
    let rig = Rig()
    rig.matcher.outcome = VerificationOutcome()
    rig.matcher.outcome.mismatched = true
    rig.faceAbsent(during: 2..<10)
    rig.run(until: 120)
    #expect(rig.matcher.callCount == LockScreenUnlocker.maxScansPerEpisode)
    #expect(rig.typist.typed.isEmpty)
}

@Test func aRejectedPasswordIsTypedOnceAfterArmingByAbsence() {
    let rig = Rig(unlocks: false)
    rig.faceAbsent(during: 2..<10)
    rig.run(until: 120)
    #expect(rig.typist.typed.count == 1)
    #expect(rig.settings.lockScreenNeedsPassword)
}

// MARK: - Stopping and starting over

@Test func aNewLockWaitsForDepartureAgain() {
    let rig = Rig()
    rig.faceAbsent(during: 2..<10)
    rig.run(until: 15)
    #expect(rig.typist.typed.count == 1)
    rig.recorder.clear()
    rig.system.locked = true
    rig.run(until: 60)
    #expect(rig.typist.typed.count == 1)
    #expect(rig.recorder.events == [.lockScreenWaitingForDeparture])
}

@Test func relockingRightAfterAWakeUnlockWaitsForDeparture() {
    let rig = Rig()
    rig.system.locked = false
    rig.unlocker.tick()
    rig.system.systemSleepTime += 600
    rig.system.locked = true
    #expect(rig.unlocker.tick() == .unlocked)
    #expect(rig.unlocker.tick() == .notLocked)
    rig.system.locked = true
    #expect(rig.unlocker.tick() == .waitingForDeparture)
}

@Test(arguments: ["unlock", "unknown", "pause", "disable", "stop", "display sleep"], [false, true])
func watchingStopsPromptly(reason: String, armed: Bool) {
    let rig = Rig()
    if armed {
        rig.system.camera = { _ in .frame(.noFace) }
        #expect(rig.unlocker.tick() == .waitingForReturn)
    }
    let start = rig.system.now
    rig.system.camera = { time in
        if time > start + 0.15 {
            switch reason {
            case "unlock": rig.system.locked = false
            case "unknown": rig.system.locked = nil
            case "pause": rig.settings.paused = true
            case "disable": rig.settings.lockScreenEnabled = false
            case "stop": rig.unlocker.stop()
            default: rig.system.displayAwake = false
            }
        }
        // Even when the last frame is the one being waited for.
        return .frame(armed && time > start + 0.05 ? .face : .noFace)
    }
    #expect(rig.unlocker.tick() == (armed ? .waitingForReturn : .waitingForDeparture))
    #expect(rig.system.now - start < 0.5)
    #expect(rig.matcher.callCount == 0)
    #expect(rig.typist.typed.isEmpty)
}
