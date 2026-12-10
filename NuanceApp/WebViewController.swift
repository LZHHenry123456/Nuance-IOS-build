import UIKit
import WebKit

final class WebViewController: UIViewController, WKScriptMessageHandler, WKUIDelegate, WKNavigationDelegate {

    private static let startURL = URL(string: "https://app.nuancelabs.ai/")!

    private var webView: WKWebView!
    private var userController: WKUserContentController!
    private var progressView: UIProgressView!
    private var captionLabel: UILabel!
    private var avatarButton: UIButton!

    private var captionSeq = 0
    private var hideWorkItem: DispatchWorkItem?
    private var progressObservation: NSKeyValueObservation?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.043, green: 0.043, blue: 0.070, alpha: 1)
        setupWebView()
        setupOverlays()
        webView.load(URLRequest(url: WebViewController.startURL))
    }

    // MARK: - WebView

    private func setupWebView() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()

        let controller = WKUserContentController()
        controller.add(self, name: "NuanceBridge")
        if let script = Injector.userScript() {
            controller.addUserScript(script)
        }
        config.userContentController = controller
        userController = controller

        webView = WKWebView(frame: .zero, configuration: config)
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = view.backgroundColor
        webView.scrollView.backgroundColor = view.backgroundColor
        // 去掉 "wv" 标记，尽量让 Google 登录不判定为内嵌浏览器
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
            + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        progressView = UIProgressView(progressViewStyle: .bar)
        progressView.progressTintColor = UIColor(red: 0.486, green: 0.361, blue: 1, alpha: 1)
        progressView.trackTintColor = .clear
        progressView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(progressView)
        NSLayoutConstraint.activate([
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2)
        ])
        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] web, _ in
            let p = Float(web.estimatedProgress)
            self?.progressView.progress = p
            self?.progressView.isHidden = p >= 0.999
        }
    }

    private func setupOverlays() {
        captionLabel = UILabel()
        captionLabel.textColor = .white
        captionLabel.font = .boldSystemFont(ofSize: captionFontSize)
        captionLabel.textAlignment = .center
        captionLabel.numberOfLines = 0
        captionLabel.isUserInteractionEnabled = false
        captionLabel.alpha = 0
        captionLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(captionLabel)
        NSLayoutConstraint.activate([
            captionLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            captionLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            captionLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -72)
        ])

        avatarButton = UIButton(type: .custom)
        avatarButton.setImage(UIImage(named: "ic_avatar") ?? UIImage(systemName: "person.crop.circle"), for: .normal)
        avatarButton.tintColor = .white
        avatarButton.alpha = 0.75
        avatarButton.addTarget(self, action: #selector(openAccountMenu), for: .touchUpInside)
        avatarButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(avatarButton)
        NSLayoutConstraint.activate([
            avatarButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            avatarButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            avatarButton.widthAnchor.constraint(equalToConstant: 38),
            avatarButton.heightAnchor.constraint(equalToConstant: 38)
        ])

        // 设置入口不在这：由站点账号菜单里的 Settings 项触发（inject.js 劫持）
    }

    private var captionFontSize: CGFloat {
        switch Prefs.captionSize {
        case 0: return 14
        case 2: return 21
        default: return 17
        }
    }

    static func jsString(_ s: String) -> String {
        var out = "\""
        for ch in s.unicodeScalars {
            switch ch {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if ch.value < 0x20 {
                    out += String(format: "\\u%04x", ch.value)
                } else {
                    out.unicodeScalars.append(ch)
                }
            }
        }
        return out + "\""
    }

    // MARK: - 字幕

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "NuanceBridge", let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        switch type {
        case "caption":
            handleCaption(body["text"] as? String ?? "")
        case "settings":
            openSettings()
        case "translate":
            let id = body["id"] as? String ?? ""
            let text = body["text"] as? String ?? ""
            Translator.shared.translate(text) { [weak self] zh in
                let js = "window.__nzTr&&window.__nzTr(\(Self.jsString(id)),\(Self.jsString(zh ?? "")))"
                self?.webView.evaluateJavaScript(js, completionHandler: nil)
            }
        default:
            break
        }
    }

    private func handleCaption(_ text: String) {
        let mode = Prefs.captionMode
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        captionSeq += 1
        let seq = captionSeq

        guard mode != 0, !trimmed.isEmpty else {
            hideCaption()
            return
        }
        if mode == 1 {
            renderCaption(en: trimmed, zh: nil)
            return
        }
        if !Translator.shared.needsTranslation(trimmed) {
            renderCaption(en: nil, zh: trimmed)
            return
        }
        guard Prefs.transReady else {
            renderCaption(en: mode == 3 ? trimmed : nil,
                          zh: L("（请在设置中配置翻译通道）", "(set a translation channel)"))
            return
        }
        renderCaption(en: mode == 3 ? trimmed : nil, zh: L("正在翻译…", "Translating…"))
        Translator.shared.translate(trimmed) { [weak self] result in
            guard let self = self, seq == self.captionSeq else { return }
            let zh = result ?? L("（翻译失败）", "(translation failed)")
            if mode == 3 {
                self.renderCaption(en: trimmed, zh: zh)
            } else {
                self.renderCaption(en: nil, zh: zh)
            }
        }
    }

    private func renderCaption(en: String?, zh: String?) {
        var parts: [String] = []
        if let en = en, !en.isEmpty { parts.append(en) }
        if let zh = zh, !zh.isEmpty { parts.append(zh) }
        guard !parts.isEmpty else {
            hideCaption()
            return
        }
        captionLabel.text = parts.joined(separator: "\n")
        captionLabel.font = .boldSystemFont(ofSize: captionFontSize)
        UIView.animate(withDuration: 0.18) { self.captionLabel.alpha = 1 }
        scheduleHide()
    }

    private func scheduleHide() {
        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.hideCaption() }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 9, execute: item)
    }

    private func hideCaption() {
        hideWorkItem?.cancel()
        UIView.animate(withDuration: 0.2) { self.captionLabel.alpha = 0 }
    }

    // MARK: - 账户菜单与设置

    @objc private func openAccountMenu() {
        let js = "(function(){try{return window.__nzOpenMenu?window.__nzOpenMenu():false;}catch(e){return false;}})()"
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self = self else { return }
            let ok = (result as? Bool) ?? false
            if !ok {
                self.toast(L("此页无法唤起站点头像菜单，已打开本应用设置", "Couldn't open the site menu here"))
                self.openSettings()
            }
        }
    }

    @objc private func openSettings() {
        let vc = SettingsViewController()
        vc.onClose = { [weak self] in
            guard let self = self else { return }
            self.userController.removeAllUserScripts()
            if let script = Injector.userScript() {
                self.userController.addUserScript(script)
            }
            self.webView.reload()
        }
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .pageSheet
        present(nav, animated: true, completion: nil)
    }

    private func toast(_ text: String) {
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        present(alert, animated: true) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { alert.dismiss(animated: true) }
        }
    }

    // MARK: - 导航拦截

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme != "http" && scheme != "https" {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            decisionHandler(.cancel)
            return
        }
        let host = url.host?.lowercased() ?? ""
        if isInternal(host) {
            decisionHandler(.allow)
            return
        }
        if host.hasSuffix("nuancelabs.ai") {
            toast(L("已拦截站外/主站跳转，保持在应用内", "Blocked: staying inside the app"))
            decisionHandler(.cancel)
            return
        }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        decisionHandler(.cancel)
    }

    private func isInternal(_ host: String) -> Bool {
        if host.isEmpty { return false }
        if host == "app.nuancelabs.ai" || host == "api.nuancelabs.ai" { return true }
        if host.contains("clerk") { return true }
        if host == "accounts.google.com" || host.hasSuffix(".gstatic.com") { return true }
        if host.hasSuffix("cloudflare.com") || host.hasSuffix("livekit.cloud")
            || host == "cloud-api.livekit.io" { return true }
        return false
    }

    // MARK: - 权限

    @available(iOS 15.0, *)
    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        progressView.isHidden = true
    }
}