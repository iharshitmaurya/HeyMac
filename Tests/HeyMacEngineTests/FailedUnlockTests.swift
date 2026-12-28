import Foundation
import HeyMacCore
import OpenDirectory
import Testing
@testable import HeyMacEngine

private struct Rig {
    let system = FakeSystem()
    let matcher = FakeMatcher()
    let typist: FakeTypist
    let settings = makeTestSettings { $0.lockScreenEnabled = true }
    let recorder = EventRecorder()
    let unlocker: LockScreenUnlocker

    init(unlocks: Bool = false, check: PasswordCheck = .wrong) {
        system.passwordCheck = check
        matcher.outcome = matchedOutcome()
        typist = FakeTypist(system: system, unlocks: unlocks)
        unlocker = LockScreenUnlocker(matcher: matcher, typist: typist, settings: settings,
                                      environment: system.environment(), onEvent: { [recorder] in recorder.record($0) })
    }

    func relock() {
        system.locked = false
        unlocker.tick()
        system.locked = true
    }
}

@Test func aCorrectPasswordIsRetriedOnceAndNeverBlamed() {
    let rig = Rig(check: .correct)

    #expect(rig.unlocker.tick() == .unlockFailed)
    #expect(rig.unlocker.tick() == .unlockFailed)
    #expect(rig.unlocker.tick() == .alreadyAttempted)
    #expect(rig.typist.typed.count == 2)
    #expect(rig.matcher.callCount == 2)  // the retry looked for the face again
    #expect(!rig.settings.lockScreenNeedsPassword)
    #expect(!rig.recorder.events.contains(.lockScreenPasswordRejected))

    rig.relock()
    #expect(rig.unlocker.tick() == .unlockFailed)  // face unlock is still on
}

@Test func theRetryStillHappensWhenTheFirstScanMissed() {
    let rig = Rig(check: .correct)
    rig.matcher.outcome.matched = false
    #expect(rig.unlocker.tick() == .noMatch)
    rig.matcher.outcome.matched = true

    #expect(rig.unlocker.tick() == .unlockFailed)
    #expect(rig.unlocker.tick() == .unlockFailed)
    #expect(rig.unlocker.tick() == .alreadyAttempted)
    #expect(rig.typist.typed.count == 2)
}

@Test func theRetryNeedsAMatchingFace() {
    let rig = Rig(check: .correct)
    #expect(rig.unlocker.tick() == .unlockFailed)
    rig.matcher.outcome.matched = false
    #expect(rig.unlocker.tick() == .noMatch)
    #expect(rig.typist.typed.count == 1)
}

@Test func aWrongPasswordIsTypedAndCheckedOnlyOnce() {
    let rig = Rig(check: .wrong)
    #expect(rig.unlocker.tick() == .passwordRejected)
    rig.relock()
    #expect(rig.unlocker.tick() == .blocked(VerificationGate.passwordRejected))
    #expect(rig.typist.typed.count == 1)
    #expect(rig.system.checkCount == 1)
}

@Test func anUncheckablePasswordIsBlamedOnlyOnTheSecondLock() {
    let rig = Rig(check: .unknown)
    #expect(rig.unlocker.tick() == .unlockFailed)
    #expect(rig.unlocker.tick() == .alreadyAttempted)
    #expect(!rig.settings.lockScreenNeedsPassword)

    rig.relock()
    #expect(rig.unlocker.tick() == .passwordRejected)
    #expect(rig.settings.lockScreenNeedsPassword)
    #expect(rig.typist.typed.count == 2)
}

@Test func typingWaitsForThePauseInTheUsersOwn() {
    let rig = Rig(unlocks: true)
    rig.system.secondsSinceKeyPress = 0.1
    rig.system.onSleep = {
        if rig.system.secondsSinceKeyPress < LockScreenUnlocker.keyboardQuiet { #expect(rig.typist.typed.isEmpty) }
        rig.system.secondsSinceKeyPress += 0.3
    }
    #expect(rig.unlocker.tick() == .unlocked)
    #expect(rig.typist.typed.count == 1)
}

@Test func aMatchIsDroppedIfTheUserKeepsTyping() {
    let rig = Rig(unlocks: true)
    rig.system.secondsSinceKeyPress = 0.1
    #expect(rig.unlocker.tick() == .userTyping)
    #expect(rig.typist.typed.isEmpty)
    #expect(rig.recorder.events == [.lockScreenScanning, .lockScreenScanEnded])

    rig.system.secondsSinceKeyPress = 60
    #expect(rig.unlocker.tick() == .unlocked)  // a fresh scan, not the old match
    #expect(rig.matcher.callCount == 2)
}

@Test func nothingIsTypedIfTheUserUnlocksTheMacThemselves() {
    let rig = Rig(unlocks: true)
    rig.system.secondsSinceKeyPress = 0.1
    rig.system.onSleep = { rig.system.locked = false }
    #expect(rig.unlocker.tick() == .userTyping)
    #expect(rig.typist.typed.isEmpty)
}

@Test func theFieldIsClearedBeforeThePasswordIsTyped() {
    typealias Press = KeystrokeInjector.Press
    #expect(KeystrokeInjector.presses(for: "aé😀") == [
        Press(virtualKey: KeystrokeInjector.rightArrowKey, command: true),
        Press(virtualKey: KeystrokeInjector.deleteKey, command: true),
        Press(virtualKey: 0, unicode: Array("a".utf16)),
        Press(virtualKey: 0, unicode: Array("é".utf16)),
        Press(virtualKey: 0, unicode: Array("😀".utf16)),
        Press(virtualKey: KeystrokeInjector.returnKey),
    ])
}

@Test func onlyInvalidCredentialsMeanAWrongPassword() {
    func result(_ code: ODFrameworkErrors) -> PasswordCheck {
        LocalPasswordChecker.result(for: NSError(domain: ODFrameworkErrorDomain, code: Int(code.rawValue)))
    }
    #expect(result(kODErrorCredentialsInvalid) == .wrong)
    #expect(result(kODErrorCredentialsServerUnreachable) == .unknown)
    #expect(result(kODErrorCredentialsAccountTemporarilyLocked) == .unknown)
    #expect(LocalPasswordChecker.result(for: NSError(domain: NSCocoaErrorDomain, code: 5000)) == .unknown)
}
