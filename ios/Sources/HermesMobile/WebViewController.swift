import UIKit
import WebKit
import LocalAuthentication

final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    private let webView: WKWebView = {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        if let file = Bundle.main.url(forResource:"Mobile", withExtension:"js"),
           let source = try? String(contentsOf:file, encoding:.utf8) {
            cfg.userContentController.addUserScript(WKUserScript(source:source, injectionTime:.atDocumentStart, forMainFrameOnly:true))
        }
        cfg.allowsInlineMediaPlayback = true
        cfg.applicationNameForUserAgent = "HermesMobileWebApp/2.2"
        return WKWebView(frame: .zero, configuration:cfg)
    }()
    private let cover = UIView(), body = UILabel(), button = UIButton(type:.system), field = UITextField()
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]
    private let home = (Bundle.main.object(forInfoDictionaryKey:"HermesDefaultOrigin") as? String).flatMap { URL(string:$0) }
    private lazy var access = home.map { DeviceAccess($0) }
    private var busy = false, unlocked = false, started = false, pairing = false, loaded = false
    private var background: Date?, renewed = Date.distantPast
    private var timer: Timer?
    private var generation = 0
    private var context: LAContext?
    private var cleanup: Task<Void,Never>?
    private var preflight: Task<DeviceAccess.Challenge?,Never>?
    private var loading = false
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.title = "Hermes"
        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName:"arrow.clockwise"), style:.plain,target:self,action:#selector(retry))
        navigationItem.rightBarButtonItem?.accessibilityLabel = "重新连接"
        webView.navigationDelegate = self; webView.uiDelegate = self
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.keyboardDismissMode = .interactive
        let store = webView.configuration.websiteDataStore
        cleanup = Task { @MainActor in
            let transient = WKWebsiteDataStore.allWebsiteDataTypes().subtracting([WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache])
            await store.removeData(ofTypes:transient, modifiedSince:Date.distantPast)
        }
        cover.backgroundColor = .systemBackground
        for v in [webView,cover] {
            v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v)
            let safe = view.safeAreaLayoutGuide
            NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo:safe.leadingAnchor),v.trailingAnchor.constraint(equalTo:safe.trailingAnchor),v.topAnchor.constraint(equalTo:safe.topAnchor),v.bottomAnchor.constraint(equalTo: v === webView ? view.keyboardLayoutGuide.topAnchor : safe.bottomAnchor)])
        }
        let logo = UIImageView(image:UIImage(systemName:"lock.shield.fill",withConfiguration:UIImage.SymbolConfiguration(pointSize:42)))
        logo.contentMode = .center; logo.tintColor = .systemTeal
        let title = UILabel(); title.text = "我的电脑"; title.font = .preferredFont(forTextStyle:.title2); title.textAlignment = .center
        body.textAlignment = .center; body.textColor = .secondaryLabel; body.numberOfLines = 0; body.font = .preferredFont(forTextStyle:.body)
        field.keyboardType = .numberPad; field.isSecureTextEntry = true; field.placeholder = "12 位一次性配对码"; field.textAlignment = .center; field.borderStyle = .roundedRect
        button.configuration = .filled(); button.addTarget(self,action:#selector(submit),for:.touchUpInside)
        let stack = UIStackView(arrangedSubviews:[logo,title,body,field,button]); stack.axis = .vertical; stack.spacing = 16
        let scroll = UIScrollView(); scroll.keyboardDismissMode = .interactive
        scroll.translatesAutoresizingMaskIntoConstraints = false; cover.addSubview(scroll)
        stack.translatesAutoresizingMaskIntoConstraints = false; scroll.addSubview(stack)
        let frame = scroll.frameLayoutGuide, content = scroll.contentLayoutGuide
        let minHeight = content.heightAnchor.constraint(greaterThanOrEqualTo:frame.heightAnchor)
        let fit = content.heightAnchor.constraint(equalTo:frame.heightAnchor); fit.priority = .defaultLow
        let fieldHeight = field.heightAnchor.constraint(equalToConstant:46); fieldHeight.priority = .defaultHigh
        let buttonHeight = button.heightAnchor.constraint(equalToConstant:48); buttonHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo:cover.topAnchor), scroll.leadingAnchor.constraint(equalTo:cover.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo:cover.trailingAnchor), scroll.bottomAnchor.constraint(equalTo:view.keyboardLayoutGuide.topAnchor),
            content.widthAnchor.constraint(equalTo:frame.widthAnchor), minHeight, fit,
            stack.leadingAnchor.constraint(equalTo:content.leadingAnchor,constant:24), stack.trailingAnchor.constraint(equalTo:content.trailingAnchor,constant:-24),
            stack.topAnchor.constraint(greaterThanOrEqualTo:content.topAnchor,constant:12), stack.bottomAnchor.constraint(lessThanOrEqualTo:content.bottomAnchor,constant:-12),
            stack.centerYAnchor.constraint(equalTo:content.centerYAnchor), fieldHeight, buttonHeight])
        NotificationCenter.default.addObserver(self, selector:#selector(keyboard(_:)), name:UIResponder.keyboardWillShowNotification, object:nil)
        NotificationCenter.default.addObserver(self, selector:#selector(keyboard(_:)), name:UIResponder.keyboardWillHideNotification, object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(pause),name:UIApplication.didEnterBackgroundNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(resume),name:UIApplication.didBecomeActiveNotification,object:nil)
        timer = Timer.scheduledTimer(withTimeInterval:60,repeats:true) { [weak self] _ in self?.renew() }
        show("正在验证身份…",wait:true)
    }
    @objc private func keyboard(_ note:Notification) {
        let typing = note.name == UIResponder.keyboardWillShowNotification && cover.isHidden
        navigationController?.setNavigationBarHidden(typing, animated:false)
    }
    deinit { timer?.invalidate(); preflight?.cancel() }
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); if !started { resume() } }
    private func show(_ text:String, pair:Bool = false, wait:Bool = false) {
        navigationController?.setNavigationBarHidden(false,animated:false)
        webView.isHidden = true; cover.isHidden = false; body.text = text; field.isHidden = !pair
        button.isHidden = wait; button.setTitle(pair ? "配对并进入" : "重试", for:.normal)
        pairing = pair
    }
    @objc private func pause() {
        background = Date(); generation += 1; busy = false; context?.invalidate(); context = nil
        preflight?.cancel(); preflight = nil
        field.text = nil; view.endEditing(true); show("已锁定",wait:true)
    }
    @objc private func resume() {
        guard UIApplication.shared.applicationState == .active, !busy else { return }
        if !started { started = true; background = nil; unlock(); return }
        guard let since = background else { return }; background = nil
        if !unlocked || Date().timeIntervalSince(since) >= 30 { unlock() }
        else if loaded && Date().timeIntervalSince(renewed) < 300 { reveal() }
        else { connect() }
    }
    private func unlock() {
        guard !busy else { return }; busy = true; unlocked = false; show("正在验证身份…",wait:true)
        if let client = access { preflight = Task { try? await client.challenge() } }
        let ctx = LAContext(); context = ctx; let version = generation
        ctx.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:"进入电脑上的 Hermes") { [weak self] ok,_ in
            DispatchQueue.main.async {
                guard let self = self, version == self.generation else { return }
                self.context = nil; self.busy = false; self.unlocked = ok
                if ok { self.connect() } else { self.preflight?.cancel(); self.preflight = nil; self.show("请用 Face ID 或手机密码解锁。") }
            }
        }
    }
    @objc private func retry() { guard !busy else { return }; loaded = false; if unlocked { connect() } else { unlock() } }
    @objc private func submit() {
        guard pairing && unlocked else { retry(); return }
        let code = field.text ?? ""; field.text = nil; field.resignFirstResponder()
        guard code.range(of:"^[0-9]{12}$",options:.regularExpression) != nil else { show("请输入电脑上显示的 12 位数字。",pair:true); return }
        connect(code)
    }
    private func renew() {
        if UIApplication.shared.applicationState == .active && unlocked && loaded && cover.isHidden && Date().timeIntervalSince(renewed) > 300 { connect(quiet:true) }
    }
    private func reveal() { if unlocked && background == nil { cover.isHidden = true; webView.isHidden = false } }
    private func connect(_ code:String = "", quiet:Bool = false) {
        guard !busy && unlocked else { return }
        guard let url = home, url.scheme == "https", let client = access else { show("此版本缺少安全入口，请安装专用包。") ; return }
        busy = true; let version = generation
        let pending = preflight; preflight = nil
        if !quiet { show("正在连接电脑…",wait:true) }
        Task { @MainActor in
            defer { if version == generation { busy = false } }
            do {
                let nonce = await pending?.value
                guard generation == version && unlocked else { return }
                let cookie = try await client.authorize(code:code, prepared:nonce)
                await cleanup?.value; cleanup = nil
                guard generation == version else { return }
                await webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie)
                guard generation == version else { return }
                renewed = Date()
                if !loaded { loading = true; webView.load(URLRequest(url:url)) } else { reveal() }
            } catch {
                guard generation == version else { return }
                switch error {
                case AccessError.pairing: loaded = false; show("在电脑上双击「配对手机」，输入显示的数字。",pair:true)
                case AccessError.rejected: loaded = false; show("配对码错误、过期或请求过多。请在电脑上重新生成。",pair:true)
                case AccessError.hardware, AccessError.storage: show("无法使用安全密钥。请检查手机锁屏密码和 App 钥匙串权限。")
                default: if !quiet || Date().timeIntervalSince(renewed)>900 { showError() }
                }
            }
        }
    }
    private func showError() { loaded = false; show("连接中断，请确认电脑已开机、网页访问已就绪。") }
    private func matches(_ url: URL) -> Bool { url.scheme == "https" && url.host == home?.host && url.port == home?.port && url.user == nil && url.password == nil }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loaded = false; if unlocked && background == nil { retry() } }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) { loading = false; loaded = true; reveal() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { if (error as NSError).code != NSURLErrorCancelled { showError() } }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { if (error as NSError).code != NSURLErrorCancelled { showError() } }
    func webView(_ webView:WKWebView, decidePolicyFor action:WKNavigationAction, decisionHandler:@escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        if url.scheme == "blob", let from = URL(string:String(url.absoluteString.dropFirst(5))), matches(from) { decisionHandler(.download); return }
        guard matches(url) || (action.targetFrame?.isMainFrame == false && url.absoluteString == "about:blank") else { decisionHandler(.cancel); return }
        decisionHandler(action.shouldPerformDownload ? .download : .allow)
    }
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard navigationResponse.isForMainFrame else {
            decisionHandler(.allow)
            return
        }
        if let http = navigationResponse.response as? HTTPURLResponse {
            if http.statusCode >= 400 { decisionHandler(.cancel); showError(); return }
            if http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().contains("attachment") == true {
                decisionHandler(.download); return
            }
        }
        let mime = (navigationResponse.response.mimeType ?? "").lowercased()
        if mime.contains("html") || mime.contains("json") {
            decisionHandler(.allow)
        } else {
            decisionHandler(.download)
        }
    }

    // MARK: - WKUIDelegate

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, matches(url) {
            webView.load(navigationAction.request)
        }
        return nil
    }

    // MARK: - WKDownloadDelegate

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload,
                  decideDestinationUsing response: URLResponse,
                  suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("HermesDownloads", isDirectory: true).appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let leaf = (suggestedFilename as NSString).lastPathComponent
        let name = ["", ".", "..", "/"].contains(leaf) ? "download" : leaf
        let dest = dir.appendingPathComponent(name)
        guard dest.standardizedFileURL.deletingLastPathComponent().path == dir.standardizedFileURL.path else { completionHandler(nil); return }
        downloadDestinations[ObjectIdentifier(download)] = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloadDestinations[ObjectIdentifier(download)] else { return }
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
        let av = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = av.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        av.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        present(av, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let target = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) { try? FileManager.default.removeItem(at: target.deletingLastPathComponent()) }
        let alert = UIAlertController(title: "下载失败", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}