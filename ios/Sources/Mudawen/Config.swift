import UIKit

/// Where the app points. The address comes from Info.plist `MudawenURL` (project.yml / CI input), so
/// moving the site to another domain only needs a rebuild, no code change.
enum Config {
    static let startURL: URL = {
        let s = (Bundle.main.object(forInfoDictionaryKey: "MudawenURL") as? String)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return URL(string: s.hasPrefix("https://") ? s : "https://mudawen.app/")!
    }()

    /// The app's own pages (the configured host, plus the AI Studio address while the domain moves).
    static func isAppHost(_ host: String?) -> Bool {
        guard let h = host?.lowercased() else { return false }
        let own = (startURL.host ?? "").lowercased()
        return h == own || h == "mudawen.app" || h.hasSuffix(".mudawen.app") || h == "mudawn.ai.studio"
    }

    /// Google / Firebase sign-in pages: they open in the in-app sign-in sheet, never in Safari,
    /// so the result comes back to the app.
    static func isAuthHost(_ host: String?) -> Bool {
        guard let h = host?.lowercased() else { return false }
        return h.hasSuffix(".firebaseapp.com") || h.hasSuffix(".web.app")
            || h == "google.com" || h.hasSuffix(".google.com") || h.hasSuffix(".google.com.sa")
            || h.hasSuffix(".gstatic.com") || h.hasSuffix(".googleapis.com")
            || h.hasSuffix(".googleusercontent.com") || h == "accounts.youtube.com"
    }

    /// Google refuses sign-in from embedded web views by their user agent ("disallowed_useragent").
    /// WKWebView *is* Safari's engine, so it presents itself exactly like Safari on this device.
    static var safariUserAgent: String {
        let v = UIDevice.current.systemVersion.split(separator: ".").map(String.init)
        let major = v.first ?? "17", minor = v.count > 1 ? v[1] : "0"
        let osToken = v.prefix(3).joined(separator: "_")
        if UIDevice.current.userInterfaceIdiom == .pad {
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(major).\(minor) Safari/605.1.15"
        }
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(osToken) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(major).\(minor) Mobile/15E148 Safari/604.1"
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
