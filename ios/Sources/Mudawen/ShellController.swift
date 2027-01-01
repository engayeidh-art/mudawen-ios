import UIKit
import WebKit

/// Root screen: the site in a WKWebView, a branded splash until the first page is up, an Arabic
/// "no connection" screen with retry, and the camera picture behind the page while it is on.
final class ShellController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate,
                             WKScriptMessageHandler, WKScriptMessageHandlerWithReply, UIAdaptivePresentationControllerDelegate {
    private(set) var web: WKWebView!
    let camera = CameraEngine()
    let signIn = SignIn()
    private let refresh = UIRefreshControl()
    private let splash = UIView()
    private let failView = UIView()
    private var splashTimer: Timer?
    private var firstLoadDone = false
    private var pendingDownloads: [ObjectIdentifier: URL] = [:]
    private weak var popup: WKWebView?

    override var preferredStatusBarStyle: UIStatusBarStyle { splash.isHidden && !camera.isOn ? .darkContent : .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .paper

        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true                 // live camera preview inside the page
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.websiteDataStore = .default()                    // keeps sign-in, IndexedDB/offline data
        cfg.limitsNavigationsToAppBoundDomains = true        // needed for the site's offline copy (service worker)
        cfg.applicationNameForUserAgent = "Version/17.0 Safari/604.1 MudawenApp/\(Config.appVersion)"
        cfg.userContentController.addUserScript(Bridge.userScript)
        cfg.userContentController.add(WeakHandler(self), name: Bridge.handlerName)
        cfg.userContentController.addScriptMessageHandler(WeakReplyHandler(self), contentWorld: .page, name: Bridge.callsName)

        web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.isOpaque = false
        web.backgroundColor = .paper
        web.scrollView.backgroundColor = .paper
        web.allowsLinkPreview = false
        #if DEBUG
        if #available(iOS 16.4, *) { web.isInspectable = true }   // Safari ▸ Develop on a Mac
        #endif
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(camera.view)                         // behind the page
        view.addSubview(web)
        // Top: below the status bar (the site's header is not drawn under it). Bottom: full height,
        // the site pads its bottom bars with env(safe-area-inset-bottom).
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        // Pull down to refresh (only when the page is scrolled to the top).
        refresh.addTarget(self, action: #selector(pullRefresh(_:)), for: .valueChanged)
        web.scrollView.refreshControl = refresh

        MediaStore.shared.onUploaded = { [weak self] in
            self?.web.evaluateJavaScript("window.dispatchEvent(new Event('mudawen-native-uploaded'))")
        }

        buildSplash()
        buildFailView()
        load()
    }

    private func load() {
        failView.isHidden = true
        web.load(URLRequest(url: Config.startURL))
        splashTimer?.invalidate()
        splashTimer = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in
            self?.hideSplash()        // never leave the user on the splash
        }
    }

    @objc private func pullRefresh(_ c: UIRefreshControl) {
        if web.url == nil { load() } else { web.reload() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { c.endRefreshing() }
    }

    @objc private func retry() { if web.url == nil || !firstLoadDone { load() } else { failView.isHidden = true; web.reload() } }

    // MARK: Camera behind the page

    /// While the camera is on the page is see-through and the area around it black.
    func cameraChanged() {
        let on = camera.isOn
        let color: UIColor = on ? .clear : .paper
        web.backgroundColor = color
        web.scrollView.backgroundColor = color
        web.underPageBackgroundColor = on ? .clear : nil
        view.backgroundColor = on ? .black : .paper
        web.scrollView.refreshControl = on ? nil : refresh
        web.scrollView.bounces = !on
        setNeedsStatusBarAppearanceUpdate()
    }

    private func stopCamera() {
        guard camera.isOn else { return }
        camera.stop()
        cameraChanged()
    }

    // MARK: Splash + error screen

    private func buildSplash() {
        splash.backgroundColor = .brand
        splash.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(splash)
        let mark = UIImageView(image: UIImage(named: "Mark"))
        mark.translatesAutoresizingMaskIntoConstraints = false
        let name = UILabel()
        name.text = "مدوّن"
        name.font = .systemFont(ofSize: 30, weight: .bold)
        name.textColor = .white
        name.translatesAutoresizingMaskIntoConstraints = false
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.color = .mint
        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        [mark, name, spinner].forEach(splash.addSubview)
        NSLayoutConstraint.activate([
            splash.topAnchor.constraint(equalTo: view.topAnchor),
            splash.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            splash.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            splash.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mark.centerXAnchor.constraint(equalTo: splash.centerXAnchor),
            mark.centerYAnchor.constraint(equalTo: splash.centerYAnchor, constant: -30),
            name.centerXAnchor.constraint(equalTo: splash.centerXAnchor),
            name.topAnchor.constraint(equalTo: mark.bottomAnchor, constant: 22),
            spinner.centerXAnchor.constraint(equalTo: splash.centerXAnchor),
            spinner.bottomAnchor.constraint(equalTo: splash.safeAreaLayoutGuide.bottomAnchor, constant: -40),
        ])
    }

    private func hideSplash() {
        splashTimer?.invalidate()
        guard !splash.isHidden else { return }
        UIView.animate(withDuration: 0.35, animations: { self.splash.alpha = 0 }) { _ in
            self.splash.isHidden = true
            self.setNeedsStatusBarAppearanceUpdate()
        }
    }

    private func buildFailView() {
        failView.backgroundColor = .paper
        failView.isHidden = true
        failView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(failView)
        let title = UILabel()
        title.text = "تعذّر فتح «مدوّن»"
        title.font = .systemFont(ofSize: 22, weight: .bold)
        title.textColor = .brand
        let body = UILabel()
        body.text = "تأكد من اتصال الجوال بالإنترنت ثم اضغط «إعادة المحاولة»."
        body.font = .systemFont(ofSize: 16)
        body.textColor = .darkGray
        body.numberOfLines = 0
        body.textAlignment = .center
        let button = UIButton(type: .system)
        button.setTitle("إعادة المحاولة", for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        button.backgroundColor = .brand
        button.setTitleColor(.white, for: .normal)
        button.layer.cornerRadius = 14
        button.contentEdgeInsets = UIEdgeInsets(top: 12, left: 28, bottom: 12, right: 28)
        button.addTarget(self, action: #selector(retry), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [title, body, button])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        failView.addSubview(stack)
        NSLayoutConstraint.activate([
            failView.topAnchor.constraint(equalTo: view.topAnchor),
            failView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            failView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            failView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: failView.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: failView.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: failView.trailingAnchor, constant: -32),
        ])
    }

    private func showFail() {
        hideSplash()
        failView.isHidden = false
        view.bringSubviewToFront(failView)
    }

    // MARK: Bridge

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let body = m.body as? [String: Any], let t = body["t"] as? String else { return }
        Task { @MainActor in
            switch t {
            case "haptic":
                Bridge.haptic(ms: (body["ms"] as? Double) ?? 10, pattern: (body["pattern"] as? Bool) ?? false)
            case "awake":
                Bridge.setKeepAwake((body["on"] as? Bool) ?? false)
            case "print":
                let pc = UIPrintInteractionController.shared
                pc.printFormatter = (m.webView ?? web).viewPrintFormatter()
                pc.present(animated: true)
            default: break
            }
        }
    }

    // MARK: Navigation — the site stays inside; WhatsApp, phone, mail, other sites open outside

    private func staysInside(_ url: URL) -> Bool {
        if ["about", "blob", "data"].contains(url.scheme ?? "") { return true }
        return Config.isAppHost(url.host)
    }

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        if a.shouldPerformDownload { decisionHandler(.download, preferences); return }
        guard let url = a.request.url else { decisionHandler(.allow, preferences); return }
        let mainFrame = a.targetFrame?.isMainFrame ?? true
        if mainFrame && !staysInside(url) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel, preferences); return
        }
        decisionHandler(.allow, preferences)
    }

    func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let disposition = (r.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        decisionHandler(!r.canShowMIMEType || disposition.lowercased().hasPrefix("attachment") ? .download : .allow)
    }

    func webView(_ w: WKWebView, navigationAction: WKNavigationAction, didBecome d: WKDownload) { d.delegate = self }
    func webView(_ w: WKWebView, navigationResponse: WKNavigationResponse, didBecome d: WKDownload) { d.delegate = self }

    func webView(_ w: WKWebView, didCommit n: WKNavigation!) {
        if w === web { stopCamera() }       // the page that was using it is gone
    }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        guard w === web else { return }
        firstLoadDone = true
        failView.isHidden = true
        hideSplash()
    }

    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) {
        guard w === web, !Self.ignorable(e) else { return }
        if !firstLoadDone { showFail() }
    }

    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        guard w === web, !Self.ignorable(e) else { return }
        showFail()
    }

    private static func ignorable(_ e: Error) -> Bool {
        let ns = e as NSError
        // cancelled (a newer load replaced it) / "frame load interrupted" (became a download)
        return (ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled) || (ns.domain == "WebKitErrorDomain" && ns.code == 102)
    }

    func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
        // memory pressure: reload; photos are files here and the site keeps the rest on the phone
        if w === web { stopCamera() }
        w.reload()
    }

    // MARK: Site pages opened in a new window → a sheet inside the app

    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        let url = a.request.url
        if let url, url.absoluteString != "about:blank", !staysInside(url) {
            UIApplication.shared.open(url)       // e.g. wa.me share link, maps
            return nil
        }
        // WebKit requires the configuration it gives us
        let pop = WKWebView(frame: view.bounds, configuration: c)
        pop.navigationDelegate = self
        pop.uiDelegate = self
        popup = pop

        let vc = PopupController(web: pop, onClose: { [weak self] in self?.closePopup(pop) })
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .pageSheet
        nav.presentationController?.delegate = self
        topPresenter.present(nav, animated: true)
        return pop
    }

    func webViewDidClose(_ w: WKWebView) {
        if w === popup { dismissPopupSheet() }
    }

    func presentationControllerDidDismiss(_ p: UIPresentationController) {
        if let pop = popup { closePopup(pop) }   // swiped down: tell the site the pop-up was closed
    }

    private func closePopup(_ pop: WKWebView) {
        // from inside, so the opener sees window.closed
        pop.evaluateJavaScript("window.close()") { [weak self] _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.dismissPopupSheet() }
        }
    }

    private func dismissPopupSheet() {
        popup = nil
        if let nav = presentedViewController as? UINavigationController, nav.viewControllers.first is PopupController {
            nav.dismiss(animated: true)
        }
    }

    // MARK: Camera / mic for getUserMedia — the site's own pages only; iOS still asks the user once

    func webView(_ w: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(Config.isAppHost(origin.host) ? .grant : .prompt)
    }

    // MARK: Downloads (PDF / CSV / images saved by the site) → iOS share sheet

    func download(_ d: WKDownload, decideDestinationUsing r: URLResponse, suggestedFilename name: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(name.isEmpty ? "مدوّن-ملف" : name)
        pendingDownloads[ObjectIdentifier(d)] = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ d: WKDownload) {
        guard let url = pendingDownloads.removeValue(forKey: ObjectIdentifier(d)) else { return }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 40, width: 1, height: 1)
        Bridge.haptic(ms: 30, pattern: false)
        topPresenter.present(sheet, animated: true)
    }

    func download(_ d: WKDownload, didFailWithError e: Error, resumeData: Data?) {
        pendingDownloads.removeValue(forKey: ObjectIdentifier(d))
    }

    private var topPresenter: UIViewController {
        var vc: UIViewController = self
        while let p = vc.presentedViewController { vc = p }
        return vc
    }

    // MARK: JS alert / confirm / prompt → native Arabic dialogs

    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: m, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "حسنًا", style: .default) { _ in completionHandler() })
        topPresenter.present(a, animated: true)
    }

    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: m, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "إلغاء", style: .cancel) { _ in completionHandler(false) })
        a.addAction(UIAlertAction(title: "موافق", style: .default) { _ in completionHandler(true) })
        topPresenter.present(a, animated: true)
    }

    func webView(_ w: WKWebView, runJavaScriptTextInputPanelWithPrompt p: String, defaultText: String?,
                 initiatedByFrame f: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: p, preferredStyle: .alert)
        a.addTextField { $0.text = defaultText; $0.textAlignment = .right }
        a.addAction(UIAlertAction(title: "إلغاء", style: .cancel) { _ in completionHandler(nil) })
        a.addAction(UIAlertAction(title: "موافق", style: .default) { _ in completionHandler(a.textFields?.first?.text) })
        topPresenter.present(a, animated: true)
    }
}

/// A new window of the site, shown as a sheet with a close button.
final class PopupController: UIViewController {
    private let web: WKWebView
    private let onClose: () -> Void
    init(web: WKWebView, onClose: @escaping () -> Void) {
        self.web = web; self.onClose = onClose
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() { view = web }
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "مدوّن"
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "إغلاق", style: .plain, target: self, action: #selector(close))
        navigationController?.navigationBar.tintColor = .brand
    }
    @objc private func close() { onClose() }
}

/// WKUserContentController retains its handlers; break the cycle.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}

private final class WeakReplyHandler: NSObject, WKScriptMessageHandlerWithReply {
    weak var target: WKScriptMessageHandlerWithReply?
    init(_ t: WKScriptMessageHandlerWithReply) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let target else { replyHandler(nil, "closed"); return }
        target.userContentController(c, didReceive: m, replyHandler: replyHandler)
    }
}
