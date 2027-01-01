import UIKit
import WebKit

/// The calls of src/lib/nativeApp.ts in the site. Only the site's own top page may make them.
extension ShellController {
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard m.frameInfo.isMainFrame, m.webView === web, Config.isAppHost(m.frameInfo.securityOrigin.host),
              let body = m.body as? [String: Any], let method = body["method"] as? String else {
            replyHandler(nil, "not_allowed")
            return
        }
        Task { @MainActor in
            do { replyHandler(try await answer(method, body), nil) } catch { replyHandler(nil, error.localizedDescription) }
        }
    }

    @MainActor
    private func answer(_ method: String, _ a: [String: Any]) async throws -> Any? {
        let media = MediaStore.shared
        switch method {
        case "camera.start":
            defer { cameraChanged() }
            return try await camera.start(front: a["facing"] as? String == "user", frame: rect(a["rect"]))
        case "camera.place": camera.place(rect(a["rect"]))
        case "camera.stop":
            camera.stop()
            cameraChanged()
        case "camera.zoom": camera.zoom(number(a["zoom"]) ?? 1)
        case "camera.torch": camera.torch(a["on"] as? Bool ?? false)
        case "camera.shoot":
            let jpeg = try await camera.shoot(maxDim: number(a["maxDim"]) ?? 2048, quality: number(a["quality"]) ?? 0.82)
            return ["dataUrl": "data:image/jpeg;base64," + jpeg.base64EncodedString()]

        case "media.save":
            try await media.save(meta: a["meta"] as? [String: Any] ?? [:], dataUrl: a["dataUrl"] as? String ?? "",
                                 url: a["url"] as? String ?? "", token: a["token"] as? String)
        case "media.upload":
            let done = try await media.upload(id: a["id"] as? String ?? "", token: a["token"] as? String ?? "")
            return ["state": done ? "done" : "missing"]
        case "media.update": try media.update(id: a["id"] as? String ?? "", patch: a["patch"] as? [String: Any] ?? [:])
        case "media.list": return media.list()
        case "media.read": return ["dataUrl": await media.read(id: a["id"] as? String ?? "") ?? NSNull()] as [String: Any]
        case "media.remove":
            await media.remove(ids: a["ids"] as? [String], reportId: a["reportId"] as? String, all: a["all"] as? Bool == true)

        case "auth.signIn":
            return try await signIn.run(provider: a["provider"] as? String ?? "", page: a["page"] as? String ?? "",
                                        in: view.window) ?? NSNull()
        default: throw NSError(domain: "app.mudawen", code: 1, userInfo: [NSLocalizedDescriptionKey: "unknown_method"])
        }
        return NSNull()
    }

    private func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }

    /// From the page's coordinates to this screen's (the page starts below the status bar).
    private func rect(_ v: Any?) -> CGRect {
        let r = v as? [String: Any] ?? [:]
        return CGRect(x: number(r["x"]) ?? 0, y: number(r["y"]) ?? 0,
                      width: number(r["width"]) ?? 0, height: number(r["height"]) ?? 0)
            .offsetBy(dx: web.frame.minX, dy: web.frame.minY)
    }
}
