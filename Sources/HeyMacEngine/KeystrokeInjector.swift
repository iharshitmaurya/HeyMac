import AppKit
import ApplicationServices
import CoreGraphics
import HeyMacCore

public enum KeystrokeError: Error {
    case accessibilityNotGranted
    case eventCreationFailed
    case loginWindowNotFound
    /// The lock screen went away partway through, so the rest was not typed.
    case lockScreenDismissed
}

/// Types a password into the lock screen, then presses Return. Events are posted straight to
/// loginwindow, which owns the password field: at the HID tap they would go to whatever has
/// focus, so an unlock partway through could put the rest of the password in a desktop app.
public final class KeystrokeInjector: PasswordTyping {
    public init() {}

    /// One key press: what to send, and with which modifier.
    struct Press: Equatable {
        var virtualKey: CGKeyCode
        /// Set for text: the character is injected as Unicode so keyboard layout doesn't matter.
        var unicode: [UInt16]?
        var command = false
    }

    static let returnKey: CGKeyCode = 0x24
    static let deleteKey: CGKeyCode = 0x33
    static let rightArrowKey: CGKeyCode = 0x7C
    private static let commandKey: CGKeyCode = 0x37
    private static let settle: TimeInterval = 0.012

    public func typeAndReturn(_ text: String, canContinue: () -> Bool) throws {
        guard AXIsProcessTrusted() else { throw KeystrokeError.accessibilityNotGranted }
        // Only lists this GUI session, so fast user switching can't pick another user's.
        guard let loginWindow = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.loginwindow").first
        else { throw KeystrokeError.loginWindowNotFound }
        let source = CGEventSource(stateID: .hidSystemState)
        for press in Self.presses(for: text) {
            guard canContinue() else { throw KeystrokeError.lockScreenDismissed }
            try Self.send(press, source: source, to: loginWindow.processIdentifier)
        }
    }

    /// The whole sequence. Anything already in the field is deleted first (⌘→ to the end, ⌘⌫ to
    /// the start) so a stray letter isn't typed as part of the password. Unlike ⌘A, neither
    /// key moves with the keyboard layout.
    static func presses(for text: String) -> [Press] {
        [Press(virtualKey: rightArrowKey, command: true), Press(virtualKey: deleteKey, command: true)]
            + text.map { Press(virtualKey: 0, unicode: Array(String($0).utf16)) }
            + [Press(virtualKey: returnKey)]
    }

    private static func send(_ press: Press, source: CGEventSource?, to pid: pid_t) throws {
        // Every event is made before any is posted, so a failure can't leave a key held down.
        let flags: CGEventFlags = press.command ? .maskCommand : []
        let down = try event(press.virtualKey, down: true, flags: flags, source: source)
        let up = try event(press.virtualKey, down: false, flags: flags, source: source)
        if let unicode = press.unicode {
            for event in [down, up] {
                event.keyboardSetUnicodeString(stringLength: unicode.count, unicodeString: unicode)
            }
        }
        var events = [down, up]
        if press.command {
            // Some fields ignore the flag without a real ⌘ press around it.
            events.insert(try event(commandKey, down: true, flags: .maskCommand, source: source), at: 0)
            events.append(try event(commandKey, down: false, flags: [], source: source))
        }
        for event in events {
            event.postToPid(pid)
            Thread.sleep(forTimeInterval: settle)
        }
    }

    private static func event(_ key: CGKeyCode, down: Bool, flags: CGEventFlags, source: CGEventSource?) throws -> CGEvent {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
        else { throw KeystrokeError.eventCreationFailed }
        // Set even when empty, or a modifier the user is holding would be applied to the password.
        event.flags = flags
        return event
    }
}
