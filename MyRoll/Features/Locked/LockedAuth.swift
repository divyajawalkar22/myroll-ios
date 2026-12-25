import Foundation
import LocalAuthentication

/// Asks for Face ID, Touch ID or the passcode before Locked opens. Android equivalent: `authenticateForLocked`.
@MainActor
enum LockedAuth {
    enum Answer: Equatable {
        case open
        /// The user said no.
        case cancelled
        case failed(String)
    }

    static let noPasscode = "Set a passcode in iPhone Settings to use Locked."

    /// What this iPhone uses, for the line under "Locked".
    static let method: String = {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "Passcode"
        }
    }()

    #if DEBUG && targetEnvironment(simulator)
    /// A simulator has no Face ID or passcode, so the UI tests give the answer: `-testUnlock YES` or `NO`.
    private static var testAnswer: Bool? { UserDefaults.standard.string(forKey: "testUnlock").map { $0 == "YES" } }
    #endif

    /// Without a passcode, nothing would guard Locked.
    static var isPossible: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if testAnswer != nil { return true }
        #endif
        var error: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) { return true }
        return error?.code != LAError.Code.passcodeNotSet.rawValue
    }

    static func ask() async -> Answer {
        #if DEBUG && targetEnvironment(simulator)
        if let testAnswer { return testAnswer ? .open : .cancelled }
        #endif
        guard isPossible else { return .failed(noPasscode) }
        do {
            // Asked every time: a new context never reuses an earlier answer.
            return try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open your Locked album") ? .open : .cancelled
        } catch let error as LAError {
            switch error.code {
            case .userCancel, .systemCancel, .appCancel: return .cancelled
            case .passcodeNotSet: return .failed(noPasscode)
            default: return .failed("Couldn’t open Locked. Try again.")
            }
        } catch {
            return .failed("Couldn’t open Locked. Try again.")
        }
    }
}
