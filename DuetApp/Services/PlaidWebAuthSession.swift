import Foundation
import DuetCore
#if canImport(AuthenticationServices) && canImport(UIKit)
import AuthenticationServices
import UIKit
#endif

/// Result returned when Plaid Link completes via Mobile Safari (`duet://plaid-callback`) or ASWebAuthenticationSession.
public enum PlaidWebAuthResult: Equatable, Sendable {
    /// Worker already exchanged the public token & synced the bank via POST /plaid/complete.
    case completed(
        institutionName: String,
        partnerRole: PartnerRole,
        mode: String,
        itemId: String?
    )
    /// Fallback when public_token is returned directly to the app for client-initiated exchange.
    case success(
        publicToken: String,
        institutionId: String,
        institutionName: String,
        partnerRole: PartnerRole,
        mode: String,
        itemId: String?
    )
    case cancelled
    case failed(String)
}

/// Launches the Cloudflare Worker's hosted Plaid Link flow in Mobile Safari (supporting Chase, Amex,
/// Capital One, BoA, Bilt, and Fidelity App-to-App OAuth on free Personal Teams without Universal Links)
/// and parses returning `duet://plaid-callback` deep links.
@MainActor
final class PlaidWebAuthPresenter: NSObject {
    #if canImport(AuthenticationServices) && canImport(UIKit)
    private var activeSession: ASWebAuthenticationSession?
    #endif

    /// Opens Plaid Link in real Mobile Safari so banks using iOS App-to-App OAuth (like Chase)
    /// return to the exact same Safari session instead of stranding an isolated ASWebAuthenticationSession.
    func openInSafari(launchURL: URL) async -> Bool {
        #if canImport(UIKit)
        return await withCheckedContinuation { continuation in
            UIApplication.shared.open(launchURL, options: [:]) { success in
                continuation.resume(returning: success)
            }
        }
        #else
        return false
        #endif
    }

    func present(launchURL: URL) async -> PlaidWebAuthResult {
        #if canImport(AuthenticationServices) && canImport(UIKit)
        return await withCheckedContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: launchURL,
                callbackURLScheme: "duet"
            ) { [weak self] callbackURL, error in
                Task { @MainActor in
                    self?.activeSession = nil
                    if let error {
                        if let asErr = error as? ASWebAuthenticationSessionError,
                           asErr.code == .canceledLogin {
                            continuation.resume(returning: .cancelled)
                        } else {
                            continuation.resume(returning: .failed(error.localizedDescription))
                        }
                        return
                    }

                    guard let callbackURL else {
                        continuation.resume(returning: .cancelled)
                        return
                    }
                    continuation.resume(returning: Self.parseCallbackURL(callbackURL))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session
            if !session.start() {
                self.activeSession = nil
                continuation.resume(returning: .failed("Could not open secure browser session."))
            }
        }
        #else
        return .failed("Plaid Link requires iOS.")
        #endif
    }

    static func parseCallbackURL(_ url: URL) -> PlaidWebAuthResult {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return .failed("Malformed Plaid callback URL.")
        }
        let params = Dictionary(
            (components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { _, latest in latest }
        )

        let status = params["status"] ?? ""
        switch status {
        case "completed":
            let mode = params["mode"] ?? "new"
            let itemId = params["item_id"].flatMap { $0.isEmpty ? nil : $0 }
            let partnerRole: PartnerRole = (params["partner_role"] == "partnerB") ? .partnerB : .partnerA
            let instName = params["institution_name"].flatMap { $0.isEmpty ? nil : $0 } ?? "Connected Bank"
            return .completed(
                institutionName: instName,
                partnerRole: partnerRole,
                mode: mode,
                itemId: itemId
            )
        case "success":
            let mode = params["mode"] ?? "new"
            let publicToken = params["public_token"] ?? ""
            let itemId = params["item_id"].flatMap { $0.isEmpty ? nil : $0 }
            let partnerRole: PartnerRole = (params["partner_role"] == "partnerB") ? .partnerB : .partnerA
            if mode != "update" && publicToken.isEmpty {
                return .failed("Plaid did not return a public token.")
            }
            return .success(
                publicToken: publicToken,
                institutionId: params["institution_id"] ?? "",
                institutionName: params["institution_name"] ?? "Connected Bank",
                partnerRole: partnerRole,
                mode: mode,
                itemId: itemId
            )
        case "exit":
            return .cancelled
        default:
            let errMsg = params["error"] ?? "Bank connection was not completed."
            return .failed(errMsg.isEmpty ? "Bank connection was not completed." : errMsg)
        }
    }
}

#if canImport(AuthenticationServices) && canImport(UIKit)
extension PlaidWebAuthPresenter: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
            return keyWindow
        }
        if let firstScene = scenes.first {
            return ASPresentationAnchor(windowScene: firstScene)
        }
        return ASPresentationAnchor()
    }
}
#endif
