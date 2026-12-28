import ApplicationServices
import CoreGraphics
import Foundation
import HeyMacCore

/// Everything the unlocker needs from the system, injectable for tests.
public struct LockScreenEnvironment {
    public var isLocked: () -> Bool?
    public var displayIsAwake: () -> Bool
    public var accessibilityTrusted: () -> Bool
    public var loadPassword: () throws -> String
    public var checkPassword: (String) -> PasswordCheck
    public var secondsSinceKeyPress: () -> TimeInterval
    public var wakeDisplay: () -> Void
    public var sleep: (TimeInterval) -> Void

    public init(
        isLocked: @escaping () -> Bool?, displayIsAwake: @escaping () -> Bool, accessibilityTrusted: @escaping () -> Bool,
        loadPassword: @escaping () throws -> String, checkPassword: @escaping (String) -> PasswordCheck,
        secondsSinceKeyPress: @escaping () -> TimeInterval, wakeDisplay: @escaping () -> Void, sleep: @escaping (TimeInterval) -> Void
    ) {
        self.isLocked = isLocked
        self.displayIsAwake = displayIsAwake
        self.accessibilityTrusted = accessibilityTrusted
        self.loadPassword = loadPassword
        self.checkPassword = checkPassword
        self.secondsSinceKeyPress = secondsSinceKeyPress
        self.wakeDisplay = wakeDisplay
        self.sleep = sleep
    }

    public static func live(store: SecureStore) -> LockScreenEnvironment {
        LockScreenEnvironment(
            isLocked: { isScreenLocked() },
            displayIsAwake: { CGDisplayIsAsleep(CGMainDisplayID()) == 0 },
            accessibilityTrusted: { AXIsProcessTrusted() },
            loadPassword: {
                guard let text = String(data: try store.load(StoredItems.loginPassword), encoding: .utf8) else {
                    throw SecureStoreError.decryptionFailed
                }
                return text
            },
            checkPassword: LocalPasswordChecker.check,
            // Says when a key went down, never which one.
            secondsSinceKeyPress: { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) },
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
    case noMatch
    case userTyping
    case typingFailed(String)
    case unlocked
    case passwordRejected
    /// Still locked, but nothing shows the stored password is wrong.
    case unlockFailed
    case retriesExhausted
}

/// While the screen is locked and the display is on, looks for the enrolled face and
/// types the stored password. If the screen is still locked afterwards, macOS is asked once
/// whether that password is right. If it is, one more scan and attempt is allowed; if it isn't,
/// auto-typing stops until the user saves it again, so a stale password can't lock the account
/// out. If macOS can't say, there is no retry, and a second such lock counts as wrong.
public final class LockScreenUnlocker: @unchecked Sendable {
    static let unlockConfirmationDelay: TimeInterval = 5
    static let unlockPollInterval: TimeInterval = 0.15
    static let pollInterval: TimeInterval = 0.25
    static let noMatchCooldown: TimeInterval = 3.5
    static let noFaceCooldown: TimeInterval = 1
    static let scanWindow: TimeInterval = 6
    static let maxScansPerEpisode = 2
    /// Keys the user presses would mix with the typed password, so wait for a pause this long...
    static let keyboardQuiet: TimeInterval = 1
    /// ...but not past this: by then the match is too old to act on.
    static let keyboardWait: TimeInterval = 5
    static let maxUnexplainedFailures = 2

    private let matcher: FaceMatching
    private let typist: PasswordTyping
    private let settings: EngineSettings
    private let environment: LockScreenEnvironment
    private let onEvent: (EngineEvent) -> Void
    private let stateLock = NSLock()
    private var running = false
    private var stopRequested = false
    private var attemptedThisEpisode = false
    private var retriedThisEpisode = false
    /// Locks in a row where typing failed and macOS couldn't check the password.
    private var unexplainedFailures = 0
    private var scansThisEpisode = 0
    private var lastReportedProblem: String?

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
        guard environment.isLocked() == true else {
            stateLock.withLock {
                attemptedThisEpisode = false
                retriedThisEpisode = false
                scansThisEpisode = 0
                lastReportedProblem = nil
            }
            return .notLocked
        }
        if stateLock.withLock({ attemptedThisEpisode }) { return .alreadyAttempted }
        if stateLock.withLock({ scansThisEpisode }) >= Self.maxScansPerEpisode {
            if !environment.displayIsAwake() { stateLock.withLock { scansThisEpisode = 0 } }
            return .retriesExhausted
        }
        if case .refuse(let reason) = VerificationGate.lockScreen(settings, accessibilityTrusted: environment.accessibilityTrusted()) {
            // Paused / turned off are the user's choice, not problems worth reporting.
            return reason == VerificationGate.accessibilityMissing ? report(reason) : .blocked(reason)
        }
        guard environment.displayIsAwake() else { return .displayAsleep }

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
                waitOutAnimation(Self.noMatchCooldown)
            } else {
                onEvent(.lockScreenNoFace(details: outcome.debugSummary))
                waitOutAnimation(Self.noFaceCooldown)
            }
            return .noMatch
        }

        guard waitForQuietKeyboard() else {
            onEvent(.lockScreenScanEnded)
            return .userTyping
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
                stateLock.withLock { unexplainedFailures = 0 }
                onEvent(.lockScreenUnlocked(summary: outcome.summary))
                return .unlocked
            }
        }
        return handleFailedUnlock(password)
    }

    private func handleFailedUnlock(_ password: String) -> LockScreenTick {
        let check = environment.checkPassword(password)
        let isWrong = stateLock.withLock { () -> Bool in
            switch check {
            case .wrong:
                return true
            case .correct:
                unexplainedFailures = 0
                if !retriedThisEpisode {
                    // Go through another scan rather than retyping: the face may have left by now.
                    retriedThisEpisode = true
                    attemptedThisEpisode = false
                    scansThisEpisode = min(scansThisEpisode, Self.maxScansPerEpisode - 1)
                }
                return false
            case .unknown:
                unexplainedFailures += 1
                return unexplainedFailures >= Self.maxUnexplainedFailures
            }
        }
        guard isWrong else {
            onEvent(.lockScreenScanEnded)
            _ = report(check == .correct ? "the Mac stayed locked, but the saved password is correct"
                                         : "the Mac stayed locked, and macOS couldn't check the saved password")
            return .unlockFailed
        }
        stateLock.withLock { unexplainedFailures = 0 }
        settings.lockScreenNeedsPassword = true
        onEvent(.lockScreenPasswordRejected)
        return .passwordRejected
    }

    /// False if the user kept typing, or the screen was unlocked or put to sleep meanwhile.
    private func waitForQuietKeyboard() -> Bool {
        var waited: TimeInterval = 0
        while environment.secondsSinceKeyPress() < Self.keyboardQuiet {
            guard waited < Self.keyboardWait, shouldKeepScanning else { return false }
            environment.sleep(Self.unlockPollInterval)
            waited += Self.unlockPollInterval
        }
        return shouldKeepScanning
    }

    private var shouldKeepScanning: Bool {
        !isStopRequested && !settings.paused && environment.isLocked() == true && environment.displayIsAwake()
    }

    private func waitOutAnimation(_ duration: TimeInterval) {
        var waited: TimeInterval = 0
        while waited < duration, shouldKeepScanning {
            environment.sleep(0.25)
            waited += 0.25
        }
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
