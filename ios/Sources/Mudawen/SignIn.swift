import AuthenticationServices
import CryptoKit
import UIKit

/// Google: the site's /app-login page in the system's browser sheet (Google refuses pages inside apps).
/// Apple: the system's own sheet. Both hand the page a credential; the page signs in to Firebase with it.
@MainActor
final class SignIn: NSObject {
    enum Failure: String, LocalizedError {
        case failed = "sign_in_failed", busy = "sign_in_busy", unsupported = "sign_in_unsupported"
        var errorDescription: String? { rawValue }
    }

    static let callbackScheme = "app.mudawen"
    private weak var window: UIWindow?
    private var web: ASWebAuthenticationSession?
    private var apple: CheckedContinuation<[String: Any]?, Error>?

    /// Nil when the person closed the sheet.
    func run(provider: String, page: String, in window: UIWindow?) async throws -> [String: Any]? {
        guard web == nil, apple == nil else { throw Failure.busy }
        self.window = window
        switch provider {
        case "google": return try await google(page)
        #if APPLE_SIGN_IN
        case "apple": return try await appleID()
        #endif
        default: throw Failure.unsupported
        }
    }

    private static func random(_ bytes: Int) -> String {
        var b = [UInt8](repeating: 0, count: bytes)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes, &b) == errSecSuccess else { fatalError("no random source") }
        return b.map { String(format: "%02x", $0) }.joined()
    }

    private func google(_ page: String) async throws -> [String: Any]? {
        let state = Self.random(24)
        guard var parts = URLComponents(string: page), let base = parts.url, Config.isOwnServer(base) else { throw Failure.failed }
        parts.queryItems = [URLQueryItem(name: "state", value: state)]
        let back: URL? = try await withCheckedThrowingContinuation { c in
            let s = ASWebAuthenticationSession(url: parts.url!, callbackURLScheme: Self.callbackScheme) { url, err in
                if let url { c.resume(returning: url) }
                else if (err as? ASWebAuthenticationSessionError)?.code == .canceledLogin { c.resume(returning: nil) }
                else { c.resume(throwing: err ?? Failure.failed) }
            }
            s.presentationContextProvider = self
            web = s
            if !s.start() {
                // start() reports the reason through the completion handler
                NSLog("Sign-in sheet did not open")
            }
        }
        web = nil
        guard let back else { return nil }
        var q = URLComponents()
        q.percentEncodedQuery = URLComponents(url: back, resolvingAgainstBaseURL: false)?.percentEncodedFragment
        let v = Dictionary((q.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        guard back.host == "auth", v["state"] == state, let idToken = v["id_token"], !idToken.isEmpty else { throw Failure.failed }
        var out: [String: Any] = ["idToken": idToken]
        if let a = v["access_token"] { out["accessToken"] = a }
        return out
    }

    #if APPLE_SIGN_IN
    private func appleID() async throws -> [String: Any]? {
        let nonce = Self.random(24)
        let r = ASAuthorizationAppleIDProvider().createRequest()
        r.requestedScopes = [.fullName, .email]
        r.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
        let ctl = ASAuthorizationController(authorizationRequests: [r])
        ctl.delegate = self
        ctl.presentationContextProvider = self
        var out = try await withCheckedThrowingContinuation { (c: CheckedContinuation<[String: Any]?, Error>) in
            apple = c
            ctl.performRequests()
        }
        out?["rawNonce"] = nonce
        return out
    }
    #endif
}

extension SignIn: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window ?? ASPresentationAnchor() }
}

#if APPLE_SIGN_IN
extension SignIn: ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor { window ?? ASPresentationAnchor() }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization a: ASAuthorization) {
        let c = apple
        apple = nil
        guard let id = a.credential as? ASAuthorizationAppleIDCredential,
              let token = id.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else {
            c?.resume(throwing: Failure.failed)
            return
        }
        var out: [String: Any] = ["idToken": token]
        if let code = id.authorizationCode.flatMap({ String(data: $0, encoding: .utf8) }) { out["authorizationCode"] = code }
        c?.resume(returning: out)
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError e: Error) {
        let c = apple
        apple = nil
        if (e as? ASAuthorizationError)?.code == .canceled { c?.resume(returning: nil) } else { c?.resume(throwing: e) }
    }
}
#endif
