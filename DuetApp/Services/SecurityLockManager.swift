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

    public private(set) var isLockEnabled: Bool {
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
    public var setupStatusMessage: String?
    public var needsSystemSettingsForBiometrics: Bool = false
    private var shieldGraceUntil: Date = .distantPast

    public var shouldShowPrivacyShieldWhenInactive: Bool {
        !isAuthenticating && Date() >= shieldGraceUntil
    }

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
        shieldGraceUntil = .distantPast
        if isLockEnabled {
            isUnlocked = false
        }
    }

    public func disableLock() {
        isLockEnabled = false
        isUnlocked = true
        lastAuthError = nil
        setupStatusMessage = nil
        needsSystemSettingsForBiometrics = false
        shieldGraceUntil = .distantPast
    }

    public func clearSetupMessage() {
        setupStatusMessage = nil
        needsSystemSettingsForBiometrics = false
    }

    /// Prompts the user for Face ID / Touch ID / Passcode permission and verifies identity before enabling lock.
    /// Returns `true` only if authentication succeeded and lock was turned on.
    @discardableResult
    public func requestEnableLock() async -> Bool {
        if isLockEnabled { return true }
        guard !isAuthenticating else { return false }

        isAuthenticating = true
        setupStatusMessage = nil
        needsSystemSettingsForBiometrics = false
        lastAuthError = nil
        defer { isAuthenticating = false }

        #if canImport(LocalAuthentication)
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var bioError: NSError?
        let canUseBiometrics = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &bioError)
        let biometryName = biometryDisplayName

        if canUseBiometrics {
            do {
                let success = try await context.evaluatePolicy(
                    .deviceOwnerAuthenticationWithBiometrics,
                    localizedReason: "Allow Duet to use \(biometryName) to lock your household finances."
                )
                if success {
                    activateLockAfterVerification()
                    return true
                }
                return false
            } catch let laError as LAError {
                switch laError.code {
                case .userCancel, .systemCancel, .appCancel:
                    // User dismissed prompt — keep setting off quietly.
                    return false
                case .biometryNotAvailable:
                    // Happens immediately when the user taps "Don't Allow" on iOS's Face ID permission alert.
                    setupStatusMessage = "\(biometryName) permission was denied. Enable \(biometryName) for Duet in iOS Settings to turn on app lock."
                    needsSystemSettingsForBiometrics = true
                    DuetHaptics.warning()
                    return false
                case .userFallback, .biometryLockout:
                    return await verifyWithDevicePasscodeFallback(biometryName: biometryName)
                default:
                    setupStatusMessage = laError.localizedDescription
                    DuetHaptics.warning()
                    return false
                }
            } catch {
                setupStatusMessage = error.localizedDescription
                DuetHaptics.warning()
                return false
            }
        } else {
            let laCode: LAError.Code? = bioError.flatMap { err in
                err.domain == LAError.errorDomain ? LAError.Code(rawValue: err.code) : nil
            }
            if laCode == .biometryLockout {
                return await verifyWithDevicePasscodeFallback(biometryName: biometryName)
            }
            if laCode == .biometryNotAvailable && context.biometryType != .none {
                setupStatusMessage = "\(biometryName) permission is turned off for Duet. Enable it in iOS Settings first."
                needsSystemSettingsForBiometrics = true
                DuetHaptics.warning()
                return false
            }
            // Device has no Face ID / Touch ID enrolled or no biometric hardware: fall back to passcode verification if configured.
            return await verifyWithDevicePasscodeFallback(biometryName: biometryName)
        }
        #else
        setupStatusMessage = "Biometric authentication is unavailable on this platform."
        return false
        #endif
    }

    #if canImport(LocalAuthentication)
    private func verifyWithDevicePasscodeFallback(biometryName: String) async -> Bool {
        let fallbackContext = LAContext()
        fallbackContext.localizedCancelTitle = "Cancel"
        var passcodeError: NSError?

        guard fallbackContext.canEvaluatePolicy(.deviceOwnerAuthentication, error: &passcodeError) else {
            setupStatusMessage = "Set up \(biometryName) or a device passcode in iOS Settings before enabling app lock."
            needsSystemSettingsForBiometrics = true
            DuetHaptics.warning()
            return false
        }

        do {
            let success = try await fallbackContext.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Verify your identity to enable Duet app lock."
            )
            if success {
                activateLockAfterVerification()
                return true
            }
            return false
        } catch let laError as LAError where laError.code == .userCancel || laError.code == .systemCancel || laError.code == .appCancel {
            return false
        } catch {
            setupStatusMessage = error.localizedDescription
            DuetHaptics.warning()
            return false
        }
    }
    #endif

    private func activateLockAfterVerification() {
        // Brief grace window so the privacy shield doesn't flash while iOS finishes dismissing the Face ID HUD.
        shieldGraceUntil = Date().addingTimeInterval(1.0)
        isUnlocked = true
        isLockEnabled = true
        setupStatusMessage = nil
        needsSystemSettingsForBiometrics = false
        DuetHaptics.success()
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
                    shieldGraceUntil = Date().addingTimeInterval(0.75)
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
