import SwiftUI
import WebKit
import Combine

/// WKWebView độc lập cho sheet "Mở trang web gốc".
/// Vẫn dùng `WKWebsiteDataStore.default()` nên cookie đăng nhập được chia sẻ.
final class WebController: NSObject, ObservableObject {

    @Published var progress: Double = 0
    @Published var pageTitle: String = ""
    @Published var urlString: String = ""
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var blockedURL: URL?
    @Published var alertMessage: String?
    @Published var loadError: String?

    let webView: WKWebView

    private var observations: [NSKeyValueObservation] = []

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.defaultWebpagePreferences.preferredContentMode = .mobile

        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        view.customUserAgent = WebSession.safariUserAgent

        webView = view
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self

        observations.append(view.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
            let value = webView.estimatedProgress
            DispatchQueue.main.async { self?.progress = value }
        })
        observations.append(view.observe(\.title, options: [.new]) { [weak self] webView, _ in
            let value = webView.title ?? ""
            DispatchQueue.main.async { self?.pageTitle = value }
        })
        observations.append(view.observe(\.canGoBack, options: [.new]) { [weak self] webView, _ in
            let value = webView.canGoBack
            DispatchQueue.main.async { self?.canGoBack = value }
        })
        observations.append(view.observe(\.canGoForward, options: [.new]) { [weak self] webView, _ in
            let value = webView.canGoForward
            DispatchQueue.main.async { self?.canGoForward = value }
        })
    }

    func load(_ url: URL) {
        blockedURL = nil
        loadError = nil
        webView.load(URLRequest(url: url))
    }

    func reload() {
        blockedURL = nil
        loadError = nil
        if webView.url != nil {
            webView.reload()
        } else {
            load(WebSession.changePasswordURL)
        }
    }

    func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    func goForward() {
        if webView.canGoForward { webView.goForward() }
    }
}

extension WebController: WKNavigationDelegate {

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {

        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }

        if let scheme = url.scheme?.lowercased(),
           scheme == "about" || scheme == "data" || scheme == "blob" {
            decisionHandler(.allow)
            return
        }

        if WebSession.isAllowed(url) {
            DispatchQueue.main.async { self.blockedURL = nil }
            decisionHandler(.allow)
            return
        }

        DispatchQueue.main.async { self.blockedURL = url }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.urlString = webView.url?.absoluteString ?? ""
            self.loadError = nil
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.urlString = webView.url?.absoluteString ?? ""
            self.progress = 1.0
            self.loadError = nil
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        DispatchQueue.main.async {
            self.progress = 0
            self.loadError = error.localizedDescription
        }
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        DispatchQueue.main.async {
            self.progress = 0
            self.loadError = error.localizedDescription
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

extension WebController: WKUIDelegate {

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            self.alertMessage = message
            completionHandler()
        }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        DispatchQueue.main.async {
            self.alertMessage = message
            completionHandler(true)
        }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        DispatchQueue.main.async {
            completionHandler(defaultText)
        }
    }
}

// MARK: - Sheet giao diện

struct BrowserSheet: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: WebSession
    @StateObject private var controller = WebController()

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { controller.alertMessage != nil },
            set: { newValue in
                if !newValue { controller.alertMessage = nil }
            }
        )
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if controller.progress > 0 && controller.progress < 1 {
                    ProgressView(value: controller.progress)
                        .progressViewStyle(LinearProgressViewStyle())
                }

                if let blocked = controller.blockedURL {
                    blockedBanner(url: blocked)
                }

                if let error = controller.loadError {
                    errorBanner(message: error)
                }

                WebContainerView(controller: controller)
                    .background(Color(uiColor: .systemBackground))

                bottomToolbar
            }
            .navigationTitle(controller.pageTitle.isEmpty ? "Trang web gốc" : controller.pageTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Xong") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        controller.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            controller.load(WebSession.changePasswordURL)
        }
        .onDisappear {
            session.reload()
        }
        .alert("Thông báo từ trang", isPresented: alertBinding) {
            Button("OK", role: .cancel) {
                controller.alertMessage = nil
            }
        } message: {
            Text(controller.alertMessage ?? "")
        }
    }

    private var bottomToolbar: some View {
        HStack(spacing: 26) {
            Button {
                controller.goBack()
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!controller.canGoBack)

            Button {
                controller.goForward()
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!controller.canGoForward)

            Button {
                controller.reload()
            } label: {
                Image(systemName: "arrow.clockwise")
            }

            Button {
                controller.load(WebSession.forumURL)
            } label: {
                Image(systemName: "house")
            }
        }
        .font(.title3)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .secondarySystemBackground))
    }

    private func blockedBanner(url: URL) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Đã chặn điều hướng ra ngoài haitactihon.com")
                .font(.footnote.weight(.semibold))
            Text(url.absoluteString)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
            Button {
                if let scheme = url.scheme, scheme.hasPrefix("http") {
                    UIApplication.shared.open(url)
                }
            } label: {
                Text("Mở bằng Safari")
                    .font(.footnote.weight(.semibold))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .systemYellow).opacity(0.18))
    }

    private func errorBanner(message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Không tải được trang")
                .font(.footnote.weight(.semibold))
            Text(message)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(3)
            Button {
                controller.reload()
            } label: {
                Text("Thử lại")
                    .font(.footnote.weight(.semibold))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .systemRed).opacity(0.12))
    }
}
