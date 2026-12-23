import Foundation
import Observation
#if canImport(LocalAuthentication)
import LocalAuthentication
#endif

/// Manages Face ID / Touch ID / Passcode app lock and privacy-shield masking in the iOS app switcher.
@MainActor
@Observable
public final class SecurityLockManager {
    private static let lockEnabledKey = "com.duetmoney.biometricLockEnabled"

    public var isLockEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isLockEnabled, forKey: Self.lockEnabledKey)
            if !isLockEnabled {
                isUnlocked = true
            }
        }
    }

    public var isUnlocked: Bool
    public var isAuthenticating: Bool = false
    public var lastAuthError: String?

    public init() {
        let enabled = UserDefaults.standard.bool(forKey: Self.lockEnabledKey)
        self.isLockEnabled = enabled
        self.isUnlocked = !enabled
    }

    public var biometryDisplayName: String {
        #if canImport(LocalAuthentication)
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Passcode"
        }
        #else
        return "Passcode"
        #endif
    }

    public var biometryIconName: String {
        #if canImport(LocalAuthentication)
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        default: return "lock.fill"
        }
        #else
        return "lock.fill"
        #endif
    }

    public func lockIfEnabled() {
        if isLockEnabled {
            isUnlocked = false
        }
    }

    public func authenticate() async {
        guard isLockEnabled else {
            isUnlocked = true
            return
        }
        guard !isAuthenticating else { return }
        isAuthenticating = true
        lastAuthError = nil
        defer { isAuthenticating = false }

        #if canImport(LocalAuthentication)
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var error: NSError?

        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            do {
                let success = try await context.evaluatePolicy(
                    .deviceOwnerAuthentication,
                    localizedReason: "Unlock Duet to view your household finances."
                )
                if success {
                    isUnlocked = true
                    DuetHaptics.success()
                }
            } catch {
                lastAuthError = error.localizedDescription
            }
        } else {
            // Simulator or device without passcode configured: unlock gracefully rather than deadlocking user.
            isUnlocked = true
        }
        #else
        isUnlocked = true
        #endif
    }
}
