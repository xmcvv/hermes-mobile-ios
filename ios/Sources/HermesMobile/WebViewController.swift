import UIKit
import WebKit

/// Hermes 手机端壳：WKWebView 打开 VPS 上的 Hermes 手机页面，
/// 支持文件下载（分享/存储到文件）、离线重试、下拉刷新。
final class WebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {

    static let homeURL = URL(string: "http://192.3.86.37:18095/")!

    private var webView: WKWebView!
    private let progress = UIProgressView(progressViewStyle: .bar)
    private let errorView = UIView()
    private let errorLabel = UILabel()
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]
    private var progressObservation: NSKeyValueObservation?

    override func viewDidLoad() {
        super.viewDidLoad()

        let bg = UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(white: 0.07, alpha: 1) : UIColor(white: 0.93, alpha: 1)
        }
        view.backgroundColor = bg

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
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
        progress.progressTintColor = UIColor(red: 0.03, green: 0.76, blue: 0.38, alpha: 1)
        view.addSubview(progress)

        errorView.translatesAutoresizingMaskIntoConstraints = false
        errorView.backgroundColor = bg
        errorView.isHidden = true
        view.addSubview(errorView)

        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center
        errorLabel.textColor = .secondaryLabel
        errorLabel.font = .systemFont(ofSize: 15)
        errorLabel.text = "无法连接到 Hermes\n请确认网络可用后重试"
        errorView.addSubview(errorLabel)

        let retry = UIButton(type: .system)
        retry.translatesAutoresizingMaskIntoConstraints = false
        retry.setTitle("重试", for: .normal)
        retry.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        retry.backgroundColor = UIColor(red: 0.03, green: 0.76, blue: 0.38, alpha: 1)
        retry.setTitleColor(.white, for: .normal)
        retry.layer.cornerRadius = 10
        retry.addTarget(self, action: #selector(reload), for: .touchUpInside)
        errorView.addSubview(retry)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            progress.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progress.heightAnchor.constraint(equalToConstant: 2),

            errorView.topAnchor.constraint(equalTo: view.topAnchor),
            errorView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            errorLabel.centerXAnchor.constraint(equalTo: errorView.centerXAnchor),
            errorLabel.centerYAnchor.constraint(equalTo: errorView.centerYAnchor, constant: -30),
            errorLabel.leadingAnchor.constraint(greaterThanOrEqualTo: errorView.leadingAnchor, constant: 32),
            errorLabel.trailingAnchor.constraint(lessThanOrEqualTo: errorView.trailingAnchor, constant: -32),

            retry.topAnchor.constraint(equalTo: errorLabel.bottomAnchor, constant: 20),
            retry.centerXAnchor.constraint(equalTo: errorView.centerXAnchor),
            retry.widthAnchor.constraint(equalToConstant: 120),
            retry.heightAnchor.constraint(equalToConstant: 44),
        ])

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            guard let self = self else { return }
            let p = Float(wv.estimatedProgress)
            self.progress.setProgress(p, animated: true)
            self.progress.isHidden = p >= 1.0
        }

        loadHome()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .default }

    @objc private func refreshPulled() {
        webView.reload()
    }

    @objc private func reload() {
        loadHome()
    }

    private func loadHome() {
        errorView.isHidden = true
        var req = URLRequest(url: Self.homeURL)
        req.cachePolicy = .reloadRevalidatingCacheData
        webView.load(req)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.scrollView.refreshControl?.endRefreshing()
        progress.isHidden = true
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
        showError()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        showError()
    }

    private func showError() {
        errorView.isHidden = false
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        // /api/file/<id> 一律走下载（文档类），交给 WKDownload
        if let url = navigationAction.request.url, url.path.hasPrefix("/api/file/") {
            decisionHandler(.download, preferences)
            return
        }
        decisionHandler(.allow, preferences)
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard navigationResponse.isForMainFrame else {
            decisionHandler(.allow)
            return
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
        if let url = navigationAction.request.url {
            if url.path.hasPrefix("/api/file/") {
                webView.load(navigationAction.request)
            } else if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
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
        let dir = fm.temporaryDirectory.appendingPathComponent("HermesDownloads", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var name = suggestedFilename
        if name.isEmpty { name = "download" }
        let dest = dir.appendingPathComponent(name)
        try? fm.removeItem(at: dest)
        downloadDestinations[ObjectIdentifier(download)] = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let url = downloadDestinations[ObjectIdentifier(download)] else { return }
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
        presentFile(url)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
        let alert = UIAlertController(title: "下载失败", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }

    private func presentFile(_ url: URL) {
        let av = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = av.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(av, animated: true)
    }
}
