import SwiftUI
import UIKit
import WebKit

struct YandexOAuthWebView: View {
    let url: URL
    let onTokenCaptured: (String) -> Void

    @State private var isLoading = true
    @State private var loadError: String?
    @State private var reloadTrigger = UUID()

    var body: some View {
        ZStack {
            YandexOAuthWebViewRepresentable(
                url: url,
                reloadTrigger: reloadTrigger,
                isLoading: $isLoading,
                loadError: $loadError,
                onTokenCaptured: onTokenCaptured
            )

            if isLoading && loadError == nil {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(.white)
                    Text("Загрузка Яндекс ID...")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                }
                .padding(20)
                .background(Theme.surface.opacity(0.92))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            if let err = loadError {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 36))
                        .foregroundStyle(Theme.foregroundFaint)
                    Text("Не удалось открыть Яндекс ID")
                        .font(.headline)
                        .foregroundStyle(Theme.foreground)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(Theme.foregroundDim)
                        .multilineTextAlignment(.center)
                    Button {
                        loadError = nil
                        isLoading = true
                        reloadTrigger = UUID()
                    } label: {
                        Label("Повторить", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Color.white)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
            }
        }
    }
}

private struct YandexOAuthWebViewRepresentable: UIViewRepresentable {
    let url: URL
    let reloadTrigger: UUID
    @Binding var isLoading: Bool
    @Binding var loadError: String?
    let onTokenCaptured: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, loadError: $loadError, onTokenCaptured: onTokenCaptured)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 9/255, green: 9/255, blue: 11/255, alpha: 1)
        webView.scrollView.backgroundColor = UIColor(red: 9/255, green: 9/255, blue: 11/255, alpha: 1)

        context.coordinator.lastReloadTrigger = reloadTrigger
        context.coordinator.observeURL(of: webView)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            uiView.load(URLRequest(url: url))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding private var isLoading: Bool
        @Binding private var loadError: String?
        private let onTokenCaptured: (String) -> Void
        private var captured = false
        private var urlObservation: NSKeyValueObservation?
        var lastReloadTrigger: UUID = UUID()

        init(isLoading: Binding<Bool>, loadError: Binding<String?>, onTokenCaptured: @escaping (String) -> Void) {
            self._isLoading = isLoading
            self._loadError = loadError
            self.onTokenCaptured = onTokenCaptured
        }

        func observeURL(of webView: WKWebView) {
            urlObservation = webView.observe(\.url, options: [.new]) { [weak self] _, change in
                guard let url = change.newValue ?? nil else { return }
                self?.inspect(url: url)
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.isLoading = true
                self.loadError = nil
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
            DispatchQueue.main.async {
                self.isLoading = false
            }
            if let url = webView.url {
                _ = inspect(url: url)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleError(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleError(error)
        }

        private func handleError(_ error: Error) {
            let nsErr = error as NSError
            // Ignore cancelled navigation caused by our own token interception
            if captured || nsErr.code == NSURLErrorCancelled || nsErr.code == 102 {
                return
            }
            DispatchQueue.main.async {
                self.isLoading = false
                self.loadError = error.localizedDescription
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
