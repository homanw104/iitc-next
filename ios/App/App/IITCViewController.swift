import Foundation
import UIKit
import WebKit
import Capacitor

@objc(IITCViewController)
class IITCViewController: CAPBridgeViewController, WKUIDelegate {
    private let scriptInjector = ScriptInjector()
    private let popupHandler = IITCPopupHandler()
    private var nativeInterface: IITCNativeInterface?
    private weak var capacitorUIDelegate: WKUIDelegate?
    private weak var capacitorNavigationDelegate: WKNavigationDelegate?
    private lazy var safariUserAgent: String = IITCWebViewSettings.buildSafariUserAgent()

    override func viewDidLoad() {
        scriptInjector.loadUserScript()
        super.viewDidLoad()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        publishSystemInsets()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        publishSystemInsets()
    }

    override func capacitorDidLoad() {
        super.capacitorDidLoad()

        // Capacitor installs its own WKUIDelegate after webView(with:) returns.
        // Replace it here so window.open creates an in-app popup instead of Safari.
        if let webView = webView {
            capacitorUIDelegate = webView.uiDelegate
            capacitorNavigationDelegate = webView.navigationDelegate
            webView.uiDelegate = self
            webView.navigationDelegate = self
            IITCWebViewSettings.publishSystemInsets(to: webView, from: view)
        }
    }

    override func webView(with frame: CGRect, configuration: WKWebViewConfiguration) -> WKWebView {
        IITCWebViewSettings.configureMainWebViewConfiguration(configuration)

        let webView = super.webView(with: frame, configuration: configuration)
        IITCWebViewSettings.configureMainWebView(webView, userAgent: safariUserAgent)

        let native = IITCNativeInterface(webView: webView)
        self.nativeInterface = native
        webView.configuration.userContentController.add(native, name: "IITC_Native")

        return webView
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        if webView == self.webView,
           capacitorUIDelegate !== self,
           let handledDelegate = capacitorUIDelegate,
           handledDelegate.responds(to: #selector(webView(_:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:))) {
            handledDelegate.webView?(webView, runJavaScriptAlertPanelWithMessage: message, initiatedByFrame: frame, completionHandler: completionHandler)
            return
        }

        let alertController = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alertController.addAction(UIAlertAction(title: "Ok", style: .default) { _ in
            completionHandler()
        })
        popupHandler.topViewController(from: self).present(alertController, animated: true, completion: nil)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        if webView == self.webView,
           capacitorUIDelegate !== self,
           let handledDelegate = capacitorUIDelegate,
           handledDelegate.responds(to: #selector(webView(_:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:))) {
            handledDelegate.webView?(webView, runJavaScriptConfirmPanelWithMessage: message, initiatedByFrame: frame, completionHandler: completionHandler)
            return
        }

        let alertController = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alertController.addAction(UIAlertAction(title: "Cancel", style: .default) { _ in
            completionHandler(false)
        })
        alertController.addAction(UIAlertAction(title: "Ok", style: .default) { _ in
            completionHandler(true)
        })
        popupHandler.topViewController(from: self).present(alertController, animated: true, completion: nil)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        if webView == self.webView,
           capacitorUIDelegate !== self,
           let handledDelegate = capacitorUIDelegate,
           handledDelegate.responds(to: #selector(webView(_:runJavaScriptTextInputPanelWithPrompt:defaultText:initiatedByFrame:completionHandler:))) {
            handledDelegate.webView?(webView, runJavaScriptTextInputPanelWithPrompt: prompt, defaultText: defaultText, initiatedByFrame: frame, completionHandler: completionHandler)
            return
        }

        let alertController = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alertController.addTextField { textField in
            textField.text = defaultText
        }
        alertController.addAction(UIAlertAction(title: "Cancel", style: .default) { _ in
            completionHandler(nil)
        })
        alertController.addAction(UIAlertAction(title: "Ok", style: .default) { _ in
            completionHandler(alertController.textFields?.first?.text ?? defaultText)
        })
        popupHandler.topViewController(from: self).present(alertController, animated: true, completion: nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        return popupHandler.createPopupWebView(
            from: webView,
            configuration: configuration,
            for: navigationAction,
            fallbackUserAgent: safariUserAgent,
            presentingFrom: self,
            uiDelegate: self,
            navigationDelegate: self
        )
    }

    func webViewDidClose(_ webView: WKWebView) {
        if popupHandler.isPopupWebView(webView) {
            popupHandler.closePopup(animated: true)
        }
    }

    private func publishSystemInsets() {
        if let webView = webView {
            IITCWebViewSettings.publishSystemInsets(to: webView, from: view)
        }
        popupHandler.publishInsets()
    }
}

extension IITCViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webView(_:didStartProvisionalNavigation:))) {
            handledDelegate.webView?(webView, didStartProvisionalNavigation: navigation)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webView(_:didFinish:))) {
            handledDelegate.webView?(webView, didFinish: navigation)
        }

        if popupHandler.isPopupWebView(webView) {
            popupHandler.handleDidFinish(in: webView, mainWebView: self.webView)
            return
        }

        IITCWebViewSettings.publishSystemInsets(to: webView, from: view)

        guard let url = webView.url else { return }

        if IITCUrlPolicy.isIntelSignInHandler(url) {
            webView.load(URLRequest(url: IITCUrlPolicy.intelMapURL))
            return
        }

        if IITCUrlPolicy.isInjectableIntelPage(url) {
            webView.evaluateJavaScript(scriptInjector.getInjectionJs(), completionHandler: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self, weak webView] in
                guard let self = self, let webView = webView else { return }
                IITCWebViewSettings.publishSystemInsets(to: webView, from: self.view)
                if let currentUrl = webView.url, IITCUrlPolicy.isInjectableIntelPage(currentUrl) {
                    webView.evaluateJavaScript(self.scriptInjector.getInjectionJs(), completionHandler: nil)
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webView(_:didFail:withError:))) {
            handledDelegate.webView?(webView, didFail: navigation, withError: error)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webView(_:didFailProvisionalNavigation:withError:))) {
            handledDelegate.webView?(webView, didFailProvisionalNavigation: navigation, withError: error)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webViewWebContentProcessDidTerminate(_:))) {
            handledDelegate.webViewWebContentProcessDidTerminate?(webView)
        }
    }

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if webView == self.webView,
           capacitorNavigationDelegate !== self,
           let handledDelegate = capacitorNavigationDelegate,
           handledDelegate.responds(to: #selector(WKNavigationDelegate.webView(_:didReceive:completionHandler:))) {
            handledDelegate.webView?(webView, didReceive: challenge, completionHandler: completionHandler)
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let scheme = (url.scheme ?? "").lowercased()
        let isMainFrame = navigationAction.targetFrame == nil || navigationAction.targetFrame?.isMainFrame == true
        #if DEBUG
        print("Deciding policy for URL: \(url.absoluteString)")
        #endif

        if !IITCUrlPolicy.isWebURL(url) {
            if isMainFrame {
                if UIApplication.shared.canOpenURL(url) {
                    #if DEBUG
                    print("Opening external app for scheme: \(scheme)")
                    #endif
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
                if popupHandler.isPopupWebView(webView) {
                    popupHandler.closePopup(animated: true)
                }
            }
            decisionHandler(.cancel)
            return
        }

        if IITCUrlPolicy.isIngressLink(url) {
            if isMainFrame {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                if popupHandler.isPopupWebView(webView) {
                    popupHandler.closePopup(animated: true)
                }
            }
            decisionHandler(.cancel)
            return
        }

        if popupHandler.isPopupWebView(webView) {
            popupHandler.decidePolicy(
                for: navigationAction,
                in: webView,
                mainWebView: self.webView,
                decisionHandler: decisionHandler
            )
            return
        }

        if scheme == "about" || scheme == "data" || scheme == "blob" || IITCUrlPolicy.shouldStayInAuthWebView(url) {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
            return
        }

        if isMainFrame {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.allow)
    }
}
