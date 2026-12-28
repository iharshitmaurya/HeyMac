import Foundation
import OpenDirectory

public enum PasswordCheck: Equatable, Sendable {
    case correct
    case wrong
    /// macOS couldn't say (server unreachable, account in backoff...), which is not evidence against the password.
    case unknown
}

/// Asks macOS whether a password is the current user's login password. A wrong one can count
/// as a failed login, so never call this in a loop.
public enum LocalPasswordChecker {
    public static func check(_ password: String) -> PasswordCheck {
        do {
            let node = try ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeAuthentication))
            let user = try node.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil)
            try user.verifyPassword(password)
            return .correct
        } catch {
            return result(for: error)
        }
    }

    static func result(for error: Error) -> PasswordCheck {
        let error = error as NSError
        return error.domain == ODFrameworkErrorDomain && error.code == Int(kODErrorCredentialsInvalid.rawValue) ? .wrong : .unknown
    }
}
