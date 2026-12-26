import UIKit
import WebKit
import SafariServices

/// 轻量 Hermes Webapp 壳。只加载 HTTPS 公网 Webapp，不再连接旧版 relay。
final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {

    private static let urlDefaultsKey = "HermesWebAppURL"
    private var webView: WKWebView!
    private let progress = UIProgressView(progressViewStyle: .bar)
    private let setupView = UIView()
    private let setupMessage = UILabel()
    private let urlField = UITextField()
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]
    private var progressObservation: NSKeyValueObservation?

    private let accent = UIColor(red: 0.03, green: 0.76, blue: 0.38, alpha: 1)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = "Hermes"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "gearshape"),
            style: .plain,
            target: self,
            action: #selector(openSettings)
        )
        navigationItem.leftBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "safari"), style: .plain, target: self, action: #selector(openSecureBrowser))
        navigationItem.leftBarButtonItem?.accessibilityLabel = "系统浏览器登录"
        buildViews()
        loadConfiguredHome()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .default }

    private func buildViews() {
        let bg = UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(white: 0.07, alpha: 1) : UIColor(white: 0.96, alpha: 1)
        }
        view.backgroundColor = bg

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.applicationNameForUserAgent = "HermesMobileWebApp/2.0"
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.websiteDataStore = .default()

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self

        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.allowsBackForwardNavigationGestures = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.refreshControl = UIRefreshControl()
        webView.scrollView.refreshControl?.addTarget(self, action: #selector(refreshPulled), for: .valueChanged)
        view.addSubview(webView)

        progress.translatesAutoresizingMaskIntoConstraints = false
        progress.progressTintColor = accent
        view.addSubview(progress)

        setupView.translatesAutoresizingMaskIntoConstraints = false
        setupView.backgroundColor = bg
        setupView.isHidden = true
        view.addSubview(setupView)

        let title = UILabel()
        title.translatesAutoresizingMaskIntoConstraints = false
        title.text = "连接 Hermes Webapp"
        title.font = .systemFont(ofSize: 24, weight: .semibold)
        title.textAlignment = .center
        setupView.addSubview(title)

        setupMessage.translatesAutoresizingMaskIntoConstraints = false
        setupMessage.text = "输入 VPS 上的 HTTPS 地址，例如：\nhttps://hermes.example.com"
        setupMessage.numberOfLines = 0
        setupMessage.textAlignment = .center
        setupMessage.textColor = .secondaryLabel
        setupMessage.font = .systemFont(ofSize: 15)
        setupView.addSubview(setupMessage)

        urlField.translatesAutoresizingMaskIntoConstraints = false
        urlField.borderStyle = .roundedRect
        urlField.placeholder = "https://hermes.example.com"
        urlField.keyboardType = .URL
        urlField.autocapitalizationType = .none
        urlField.autocorrectionType = .no
        urlField.clearButtonMode = .whileEditing
        setupView.addSubview(urlField)

        let save = UIButton(type: .system)
        save.translatesAutoresizingMaskIntoConstraints = false
        save.setTitle("连接", for: .normal)
        save.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        save.backgroundColor = accent
        save.setTitleColor(.white, for: .normal)
        save.layer.cornerRadius = 10
        save.addTarget(self, action: #selector(saveURL), for: .touchUpInside)
        setupView.addSubview(save)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            progress.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progress.heightAnchor.constraint(equalToConstant: 2),
            setupView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            setupView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            setupView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            setupView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            title.centerXAnchor.constraint(equalTo: setupView.centerXAnchor),
            title.centerYAnchor.constraint(equalTo: setupView.centerYAnchor, constant: -116),
            setupMessage.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 14),
            setupMessage.leadingAnchor.constraint(greaterThanOrEqualTo: setupView.leadingAnchor, constant: 28),
            setupMessage.trailingAnchor.constraint(lessThanOrEqualTo: setupView.trailingAnchor, constant: -28),
            setupMessage.centerXAnchor.constraint(equalTo: setupView.centerXAnchor),
            urlField.topAnchor.constraint(equalTo: setupMessage.bottomAnchor, constant: 24),
            urlField.leadingAnchor.constraint(equalTo: setupView.leadingAnchor, constant: 28),
            urlField.trailingAnchor.constraint(equalTo: setupView.trailingAnchor, constant: -28),
            urlField.heightAnchor.constraint(equalToConstant: 46),
            save.topAnchor.constraint(equalTo: urlField.bottomAnchor, constant: 14),
            save.centerXAnchor.constraint(equalTo: setupView.centerXAnchor),
            save.widthAnchor.constraint(equalToConstant: 140),
            save.heightAnchor.constraint(equalToConstant: 46),
        ])

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            guard let self = self else { return }
            let p = Float(wv.estimatedProgress)
            self.progress.setProgress(p, animated: true)
            self.progress.isHidden = p >= 1.0
        }
    }

    private var configuredURL: URL? {
        guard let raw = UserDefaults.standard.string(forKey: Self.urlDefaultsKey) ?? (Bundle.main.object(forInfoDictionaryKey: "HermesDefaultOrigin") as? String) else { return nil }
        return Self.validHTTPSURL(raw)
    }

    private static func validHTTPSURL(_ raw: String) -> URL? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.contains("://") { value = "https://" + value }
        guard var components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              let host = components.host,
              !host.isEmpty,
              components.path.isEmpty || components.path == "/",
              (1...65535).contains(components.port ?? 443),
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil else { return nil }
        components.scheme = "https"
        if components.path.isEmpty { components.path = "/" }
        return components.url
    }

    private func loadConfiguredHome() {
        guard let url = configuredURL else {
            showSetup(message: "首次使用请输入 VPS 上的 HTTPS Webapp 地址")
            return
        }
        setupView.isHidden = true
        loadHome(url)
    }

    private func loadHome(_ url: URL) {
        webView.isHidden = false
        navigationItem.title = url.host
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadRevalidatingCacheData
        webView.load(req)
    }

    @objc private func refreshPulled() {
        webView.scrollView.refreshControl?.endRefreshing()
        loadConfiguredHome()
    }

    @objc private func openSettings() {
        webView.stopLoading()
        urlField.text = configuredURL?.absoluteString
        showSetup(message: "修改后会保存新的 HTTPS Webapp 地址")
    }

    @objc private func saveURL() {
        guard let raw = urlField.text, let url = Self.validHTTPSURL(raw) else {
            showSetup(message: "地址无效。必须是 HTTPS 地址，不能带账号、密码、查询参数或片段")
            return
        }
        UserDefaults.standard.set(url.absoluteString, forKey: Self.urlDefaultsKey)
        view.endEditing(true)
        setupView.isHidden = true
        loadHome(url)
    }

    private func showSetup(message: String) {
        setupMessage.text = message
        setupView.isHidden = false
        webView.isHidden = true
    }

    private func showError() {
        urlField.text = configuredURL?.absoluteString
        showSetup(message: "无法连接到 Hermes Webapp\n请确认 VPS、HTTPS 和网络可用后重试")
    }

    @objc private func openSecureBrowser() {
        guard let home = configuredURL else { openSettings(); return }
        present(SFSafariViewController(url: home), animated: true)
    }

    private func matches(_ url: URL) -> Bool {
        guard let home = configuredURL else { return false }
        return url.scheme?.lowercased() == "https" && url.user == nil && url.password == nil &&
            url.host?.lowercased() == home.host?.lowercased() && (url.port ?? 443) == (home.port ?? 443)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if setupView.isHidden { loadConfiguredHome() }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let url = webView.url { navigationItem.title = url.host }
        webView.scrollView.refreshControl?.endRefreshing()
        progress.isHidden = true
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
        if (error as NSError).code != NSURLErrorCancelled { showError() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        showError()
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel, preferences)
            return
        }
        let isBlob = url.scheme == "blob" && URL(string: String(url.absoluteString.dropFirst(5))).map { matches($0) } == true
        if matches(url) || isBlob {
            decisionHandler(navigationAction.shouldPerformDownload || isBlob ? .download : .allow, preferences)
            return
        }
        if url.scheme == "https", url.host == "portal.nousresearch.com", (url.port ?? 443) == 443, url.user == nil, url.password == nil {
            decisionHandler(.allow, preferences)
            return
        }
        if navigationAction.targetFrame?.isMainFrame == false && (url.scheme == "https" || url.absoluteString == "about:blank") {
            decisionHandler(.allow, preferences)
            return
        }
        decisionHandler(.cancel, preferences)
        if url.scheme == "https" && navigationAction.navigationType == .linkActivated {
            present(SFSafariViewController(url: url), animated: true)
        } else if url.scheme == "https" && webView.url?.host == "portal.nousresearch.com" {
            openSecureBrowser()
        }
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard navigationResponse.isForMainFrame else {
            decisionHandler(.allow)
            return
        }
        if let http = navigationResponse.response as? HTTPURLResponse {
            if http.statusCode >= 500 { decisionHandler(.cancel); showError(); return }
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
        if let url = navigationAction.request.url, matches(url) || url.host == "portal.nousresearch.com" {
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