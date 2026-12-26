import ApplicationServices
import CoreGraphics
import Foundation
import HeyMacCore

/// Everything the unlocker needs from the system, injectable for tests.
public struct LockScreenEnvironment {
    public var isLocked: () -> Bool?
    public var displayIsAwake: () -> Bool
    /// Total time the system has spent asleep since boot.
    public var systemSleepTime: () -> TimeInterval
    public var accessibilityTrusted: () -> Bool
    public var loadPassword: () throws -> String
    public var wakeDisplay: () -> Void
    public var sleep: (TimeInterval) -> Void

    public init(
        isLocked: @escaping () -> Bool?, displayIsAwake: @escaping () -> Bool,
        systemSleepTime: @escaping () -> TimeInterval, accessibilityTrusted: @escaping () -> Bool,
        loadPassword: @escaping () throws -> String, wakeDisplay: @escaping () -> Void, sleep: @escaping (TimeInterval) -> Void
    ) {
        self.isLocked = isLocked
        self.displayIsAwake = displayIsAwake
        self.systemSleepTime = systemSleepTime
        self.accessibilityTrusted = accessibilityTrusted
        self.loadPassword = loadPassword
        self.wakeDisplay = wakeDisplay
        self.sleep = sleep
    }

    public static func live(store: SecureStore) -> LockScreenEnvironment {
        LockScreenEnvironment(
            isLocked: { isScreenLocked() },
            displayIsAwake: { CGDisplayIsAsleep(CGMainDisplayID()) == 0 },
            systemSleepTime: {
                // The first clock keeps counting during sleep, the second doesn't.
                let total = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW), awake = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                return (TimeInterval(total) - TimeInterval(awake)) / 1_000_000_000
            },
            accessibilityTrusted: { AXIsProcessTrusted() },
            loadPassword: {
                guard let text = String(data: try store.load(StoredItems.loginPassword), encoding: .utf8) else {
                    throw SecureStoreError.decryptionFailed
                }
                return text
            },
            wakeDisplay: {
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
                task.arguments = ["-u", "-t", "1"]
                try? task.run()
            },
            sleep: { Thread.sleep(forTimeInterval: $0) }
        )
    }
}

public enum LockScreenTick: Equatable {
    case notLocked
    case alreadyAttempted
    case blocked(String)
    case displayAsleep
    case waitingForDeparture
    case waitingForReturn
    case noMatch
    case typingFailed(String)
    case unlocked
    case passwordRejected
    case retriesExhausted
}

/// Locking the Mac doesn't mean the user has stopped looking at it, so each lock episode
/// starts unarmed: nothing is typed until the face in front of the camera has gone, or the
/// display or system has slept. Once armed, while the display is on, looks for the enrolled face and
/// types the stored password — at most once per lock episode. If the screen is still
/// locked afterwards the password is treated as wrong and auto-typing stops until the
/// user saves it again, so a stale password can't lock the account out.
public final class LockScreenUnlocker: @unchecked Sendable {
    static let unlockConfirmationDelay: TimeInterval = 5
    static let unlockPollInterval: TimeInterval = 0.15
    static let pollInterval: TimeInterval = 0.25
    static let noMatchCooldown: TimeInterval = 3.5
    static let noFaceCooldown: TimeInterval = 1
    static let scanWindow: TimeInterval = 6
    static let maxScansPerEpisode = 2

    /// The camera stays on this long after a lock, so leaving arms promptly...
    static let steadyWatchWindow: TimeInterval = 30
    /// ...then only takes brief looks: long enough to confirm an absence, cut short by a face.
    static let departureLookWindow: TimeInterval = 2.5
    static let departureLookPause: TimeInterval = 3
    /// Looks for a returning face. Pause + poll + camera start and warmup stay under 2 s.
    static let returnLookWindow: TimeInterval = 0.5
    static let returnLookPause: TimeInterval = 0.75
    static let returnFrames = 2
    /// Below this, a change in slept time is clock jitter.
    static let sleepTolerance: TimeInterval = 1
    /// The lock can become visible a moment after wake. One seen within this many polls
    /// (about 5 s) of a sleep belongs to that sleep, not to a user at the keyboard.
    static let wakeGraceTicks = 20

    private enum Arming {
        case waitingForDeparture
        /// Armed by an empty chair with the display on: scanning waits for a face.
        case waitingForReturn
        /// Armed by sleep: waking is a deliberate return, so scan right away.
        case ready
    }

    private let matcher: FaceMatching
    private let typist: PasswordTyping
    private let settings: EngineSettings
    private let environment: LockScreenEnvironment
    private let onEvent: (EngineEvent) -> Void
    private let stateLock = NSLock()
    private var running = false
    private var stopRequested = false
    private var attemptedThisEpisode = false
    private var scansThisEpisode = 0
    private var lastReportedProblem: String?
    private var arming = Arming.waitingForDeparture
    private var steadyWatchDone = false
    private var lastAnnounced: EngineEvent?
    private var lastSystemSleepTime: TimeInterval?
    private var unlockedTicksSinceSleep = LockScreenUnlocker.wakeGraceTicks

    public init(
        matcher: FaceMatching, typist: PasswordTyping, settings: EngineSettings,
        environment: LockScreenEnvironment, onEvent: @escaping (EngineEvent) -> Void
    ) {
        self.matcher = matcher
        self.typist = typist
        self.settings = settings
        self.environment = environment
        self.onEvent = onEvent
    }

    public func start() {
        let shouldStart = stateLock.withLock { () -> Bool in
            guard !running else { return false }
            running = true
            stopRequested = false
            return true
        }
        guard shouldStart else { return }
        Thread.detachNewThread { [self] in
            while !isStopRequested {
                tick()
                environment.sleep(Self.pollInterval)
            }
            stateLock.withLock { running = false }
        }
    }

    public func stop() {
        stateLock.withLock { stopRequested = true }
    }

    private var isStopRequested: Bool { stateLock.withLock { stopRequested } }

    @discardableResult
    func tick() -> LockScreenTick {
        let displayAwake = environment.displayIsAwake()
        let slept = noteSystemSleep() || !displayAwake
        guard environment.isLocked() == true else {
            stateLock.withLock {
                attemptedThisEpisode = false
                scansThisEpisode = 0
                lastReportedProblem = nil
                steadyWatchDone = false
                lastAnnounced = nil
                unlockedTicksSinceSleep = slept ? 0 : min(unlockedTicksSinceSleep + 1, Self.wakeGraceTicks)
                arming = unlockedTicksSinceSleep < Self.wakeGraceTicks ? .ready : .waitingForDeparture
            }
            return .notLocked
        }
        stateLock.withLock {
            unlockedTicksSinceSleep = Self.wakeGraceTicks
            if slept {
                arming = .ready
                scansThisEpisode = 0
            }
        }
        if stateLock.withLock({ attemptedThisEpisode }) { return .alreadyAttempted }
        if stateLock.withLock({ scansThisEpisode }) >= Self.maxScansPerEpisode { return .retriesExhausted }
        if case .refuse(let reason) = VerificationGate.lockScreen(settings, accessibilityTrusted: environment.accessibilityTrusted()) {
            // Paused / turned off are the user's choice, not problems worth reporting.
            return reason == VerificationGate.accessibilityMissing ? report(reason) : .blocked(reason)
        }
        let arming = stateLock.withLock { self.arming }
        announce(arming == .waitingForDeparture ? .lockScreenWaitingForDeparture : .lockScreenArmed)
        guard displayAwake else { return .displayAsleep }

        switch arming {
        case .waitingForDeparture: return watchForDeparture()
        case .waitingForReturn: if let notYet = watchForReturn() { return notYet }
        case .ready: break
        }

        let password: String
        do {
            password = try environment.loadPassword()
        } catch {
            return report("stored password unavailable (\(error))")
        }

        stateLock.withLock { scansThisEpisode += 1 }
        onEvent(.lockScreenScanning)
        let outcome = matcher.run(
            timeout: Self.scanWindow, requiredConsecutive: 2, waitForTurn: 0,
            keepGoing: { self.shouldKeepScanning }
        )
        guard outcome.matched else {
            if let failure = outcome.failure {
                onEvent(.lockScreenScanEnded)
                return report(failure)
            }
            if !shouldKeepScanning {
                onEvent(.lockScreenScanEnded)
            } else if outcome.mismatched {
                onEvent(.lockScreenNoMatch(details: outcome.debugSummary))
                waitOut(Self.noMatchCooldown)
            } else {
                onEvent(.lockScreenNoFace(details: outcome.debugSummary))
                waitOut(Self.noFaceCooldown)
            }
            return .noMatch
        }

        stateLock.withLock { attemptedThisEpisode = true }
        let watcher = ScreensaverWatcher(
            lockChecker: ClosureLockChecker(check: environment.isLocked), typist: typist, wakeDisplay: environment.wakeDisplay
        )
        do {
            try watcher.attemptUnlock(password: password)
        } catch {
            onEvent(.lockScreenScanEnded)
            return .typingFailed("\(error)")
        }

        // Poll rather than sleep-then-check-once: a correct password unlocks in well
        // under a second, and the HUD should appear the moment it does, not after a
        // flat wait. Still gives a wrong/stale password the full window before giving up.
        var elapsed: TimeInterval = 0
        while elapsed < Self.unlockConfirmationDelay {
            environment.sleep(Self.unlockPollInterval)
            elapsed += Self.unlockPollInterval
            if environment.isLocked() == false {
                onEvent(.lockScreenUnlocked(summary: outcome.summary))
                return .unlocked
            }
        }
        settings.lockScreenNeedsPassword = true
        onEvent(.lockScreenPasswordRejected)
        return .passwordRejected
    }

    /// Whether the system has slept since the previous tick. The polling thread is itself
    /// suspended by a closed lid, so it may never see the display asleep.
    private func noteSystemSleep() -> Bool {
        let total = environment.systemSleepTime()
        return stateLock.withLock {
            defer { lastSystemSleepTime = total }
            return lastSystemSleepTime.map { total - $0 > Self.sleepTolerance } ?? false
        }
    }

    private func watchForDeparture() -> LockScreenTick {
        let steady = !stateLock.withLock { steadyWatchDone }
        var tracker = AbsenceTracker()
        var gone = false
        let failure = matcher.watch(
            duration: steady ? Self.steadyWatchWindow : Self.departureLookWindow,
            keepGoing: { self.shouldKeepWatching },
            onFrame: { sighting, time in
                gone = tracker.observe(sighting, at: time)
                return !gone && (steady || sighting != .face)
            }
        )
        if gone, shouldKeepWatching {
            stateLock.withLock { arming = .waitingForReturn }
            announce(.lockScreenArmed)
            return .waitingForReturn
        }
        if let failure { return reportWatchFailure(failure) }
        if shouldKeepWatching {
            stateLock.withLock { steadyWatchDone = true }
            waitOut(Self.departureLookPause)
        }
        return .waitingForDeparture
    }

    /// Nil once a face is in view and a scan is worth spending on it.
    private func watchForReturn() -> LockScreenTick? {
        var faceFrames = 0
        let failure = matcher.watch(
            duration: Self.returnLookWindow, keepGoing: { self.shouldKeepWatching },
            onFrame: { sighting, _ in
                faceFrames = sighting == .face ? faceFrames + 1 : 0
                return faceFrames < Self.returnFrames
            }
        )
        if let failure { return reportWatchFailure(failure) }
        guard shouldKeepWatching else { return .waitingForReturn }
        if faceFrames >= Self.returnFrames { return nil }
        waitOut(Self.returnLookPause)
        return .waitingForReturn
    }

    private func reportWatchFailure(_ failure: String) -> LockScreenTick {
        waitOut(Self.returnLookPause)
        return report(failure)
    }

    private var shouldKeepWatching: Bool {
        guard shouldKeepScanning, settings.lockScreenEnabled else { return false }
        let slept = environment.systemSleepTime() - (stateLock.withLock { lastSystemSleepTime } ?? 0)
        return slept <= Self.sleepTolerance
    }

    private var shouldKeepScanning: Bool {
        !isStopRequested && !settings.paused && environment.isLocked() == true && environment.displayIsAwake()
    }

    private func waitOut(_ duration: TimeInterval) {
        var waited: TimeInterval = 0
        while waited < duration, shouldKeepScanning {
            environment.sleep(0.25)
            waited += 0.25
        }
    }

    private func announce(_ event: EngineEvent) {
        let isNew = stateLock.withLock { () -> Bool in
            defer { lastAnnounced = event }
            return lastAnnounced != event
        }
        if isNew { onEvent(event) }
    }

    private func report(_ problem: String) -> LockScreenTick {
        let isNew = stateLock.withLock { () -> Bool in
            defer { lastReportedProblem = problem }
            return lastReportedProblem != problem
        }
        if isNew { onEvent(.lockScreenProblem(problem)) }
        return .blocked(problem)
    }
}

struct ClosureLockChecker: LockStateChecking {
    let check: () -> Bool?
    func isLocked() -> Bool? { check() }
}
