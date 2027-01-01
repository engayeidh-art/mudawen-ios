import Foundation

/// Where the app points. The address comes from Info.plist `MudawenURL` (project.yml / CI input).
/// A new domain also has to be added to `WKAppBoundDomains` in Info.plist, or pages won't open offline.
enum Config {
    static let startURL: URL = {
        let s = (Bundle.main.object(forInfoDictionaryKey: "MudawenURL") as? String)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        #if DEBUG
        if let u = UserDefaults.standard.string(forKey: "openURL"), let url = URL(string: u) { return url }
        #endif
        return URL(string: s.hasPrefix("https://") ? s : "https://mudawen.app/")!
    }()

    /// The app's own pages.
    static func isAppHost(_ host: String?) -> Bool {
        guard let h = host?.lowercased() else { return false }
        return h == (startURL.host ?? "").lowercased() || h == "mudawen.app" || h.hasSuffix(".mudawen.app")
    }

    /// Sign-in tokens and photos only ever go to the site itself, over https.
    static func isOwnServer(_ url: URL) -> Bool {
        #if DEBUG
        if url.host == "localhost" { return true }
        #endif
        return url.scheme == "https" && isAppHost(url.host)
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    /// Sign in with Apple needs an entitlement that only a paid developer account can sign (Store configuration).
    #if APPLE_SIGN_IN
    static let appleSignIn = true
    #else
    static let appleSignIn = false
    #endif
}
