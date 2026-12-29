import SwiftUI
import UIKit
import WebKit

struct YandexOAuthWebView: UIViewRepresentable {
    let url: URL
    let onTokenCaptured: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTokenCaptured: onTokenCaptured)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 9/255, green: 9/255, blue: 11/255, alpha: 1)
        webView.scrollView.backgroundColor = UIColor(red: 9/255, green: 9/255, blue: 11/255, alpha: 1)

        context.coordinator.observeURL(of: webView)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let onTokenCaptured: (String) -> Void
        private var captured = false
        private var urlObservation: NSKeyValueObservation?

        init(onTokenCaptured: @escaping (String) -> Void) {
            self.onTokenCaptured = onTokenCaptured
        }

        func observeURL(of webView: WKWebView) {
            urlObservation = webView.observe(\.url, options: [.new]) { [weak self] _, change in
                guard let url = change.newValue ?? nil else { return }
                self?.inspect(url: url)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url, inspect(url: url) {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let url = webView.url {
                _ = inspect(url: url)
            }
        }

        @discardableResult
        private func inspect(url: URL) -> Bool {
            guard !captured else { return true }
            guard let token = Self.extractAccessToken(from: url) else { return false }
            captured = true
            DispatchQueue.main.async { [onTokenCaptured] in
                onTokenCaptured(token)
            }
            return true
        }

        static func extractAccessToken(from url: URL) -> String? {
            if let fragment = url.fragment {
                if let token = parseParam("access_token", in: fragment) {
                    return token
                }
            }
            if let query = url.query {
                if let token = parseParam("access_token", in: query) {
                    return token
                }
            }
            return nil
        }

        private static func parseParam(_ name: String, in raw: String) -> String? {
            let pairs = raw.split(separator: "&")
            for pair in pairs {
                let parts = pair.split(separator: "=", maxSplits: 1)
                if parts.count == 2 && parts[0] == name {
                    let value = String(parts[1]).removingPercentEncoding ?? String(parts[1])
                    if !value.isEmpty {
                        return value
                    }
                }
            }
            return nil
        }
    }
}
