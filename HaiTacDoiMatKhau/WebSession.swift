import Foundation
import WebKit

/// WKWebView "ẩn" dùng để điền form và đọc kết quả.
/// Dùng chung `WKWebsiteDataStore.default()` với sheet "Mở trang web gốc"
/// nên cookie đăng nhập được chia sẻ và giữ lâu dài.
final class WebSession: NSObject, ObservableObject {

    static let changePasswordURL = URL(string: "https://haitactihon.com/forum/change-password.html")!
    static let forumURL = URL(string: "https://haitactihon.com/forum/")!
    static let allowedDomain = "haitactihon.com"

    /// User-Agent giống Safari iOS để site không trả trang trắng cho WKWebView.
    static let safariUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    // MARK: - Trạng thái trang

    enum PageState: Equatable {
        case idle
        case loading
        case ready
        case needsLogin
        case notFound
        case failed(String)

        var statusText: String {
            switch self {
            case .idle:       return "Chưa tải trang"
            case .loading:    return "Đang tải trang…"
            case .ready:      return "Sẵn sàng"
            case .needsLogin: return "Cần đăng nhập"
            case .notFound:   return "Không thấy form đổi mật khẩu"
            case .failed:     return "Lỗi tải trang"
            }
        }
    }

    @Published private(set) var pageState: PageState = .idle
    @Published private(set) var isBusy: Bool = false
    @Published private(set) var log: [String] = []

    let webView: WKWebView

    private var isRunningChange = false
    private var submittedAt: Date?
    private var alertMessages: [String] = []
    private var confirmMessages: [String] = []

    // MARK: - Init

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.defaultWebpagePreferences.preferredContentMode = .mobile

        let view = WKWebView(
            frame: CGRect(x: 0, y: 0, width: 320, height: 568),
            configuration: configuration
        )
        view.allowsBackForwardNavigationGestures = false
        view.customUserAgent = Self.safariUserAgent

        webView = view
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    // MARK: - Kiểm tra domain

    static func isAllowed(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return false }
        return host == allowedDomain || host.hasSuffix("." + allowedDomain)
    }

    // MARK: - Điều khiển tải trang

    func loadPage() {
        guard !isRunningChange else { return }
        if pageState == .loading { return }
        pageState = .loading
        var request = URLRequest(url: Self.changePasswordURL)
        request.timeoutInterval = 30
        request.cachePolicy = .useProtocolCachePolicy
        append("Bắt đầu tải \(Self.changePasswordURL.absoluteString)")
        webView.load(request)
    }

    func reload() {
        guard !isRunningChange else { return }
        if webView.url != nil {
            pageState = .loading
            append("Tải lại trang…")
            webView.reload()
        } else {
            loadPage()
        }
    }

    // MARK: - Đổi mật khẩu

    @MainActor
    func changePassword(_ input: ChangePasswordInput) async -> ChangeOutcome {
        guard !isBusy else {
            return .info("Đang xử lý một yêu cầu khác, vui lòng đợi.")
        }

        isBusy = true
        isRunningChange = true
        alertMessages.removeAll()
        confirmMessages.removeAll()
        submittedAt = nil

        defer {
            isBusy = false
            isRunningChange = false
            submittedAt = nil
        }

        if pageState == .needsLogin {
            return .failure("Bạn chưa đăng nhập. Hãy bấm \"Mở trang web gốc\", đăng nhập rồi quay lại đây.")
        }

        let needsLoad: Bool
        switch pageState {
        case .idle, .loading:
            needsLoad = true
        case .failed:
            needsLoad = true
        default:
            needsLoad = (webView.url == nil)
        }

        if needsLoad {
            append("Tải lại trang trước khi điền form…")
            loadPage()
            let loaded = await waitUntil({
                self.pageState != .loading && self.pageState != .idle
            }, timeout: 25)

            if !loaded {
                return .failure("Không tải được trang đổi mật khẩu. Kiểm tra kết nối mạng rồi thử lại.")
            }
            if pageState == .needsLogin {
                return .failure("Bạn chưa đăng nhập. Hãy bấm \"Mở trang web gốc\", đăng nhập rồi quay lại đây.")
            }
        }

        append("Tiêm JavaScript điền form…")

        let arguments: [String: Any] = [
            "htUsername": input.trimmedUsername,
            "htOldPassword": input.oldPassword,
            "htNewPassword": input.newPassword,
            "htConfirmPassword": input.confirmPassword
        ]

        let result = await callAsyncJavaScript(InjectedScripts.changeScript, arguments: arguments)

        guard let jsonString = result as? String,
              let data = jsonString.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure("Không thực thi được JavaScript trên trang (trang có thể đang tải hoặc vừa chuyển hướng). Hãy thử lại.")
        }

        if let ok = object["ok"] as? Bool, ok == false {
            let errorMessage = object["error"] as? String ?? "Không tìm thấy form đổi mật khẩu."
            append("JS: \(errorMessage)")
            await refreshState()
            return .failure(errorMessage)
        }

        if let filled = object["filled"] as? [String: Bool] {
            let summary = filled
                .sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value ? "OK" : "FAIL")" }
                .joined(separator: ", ")
            append("Đã điền: \(summary)")
        }

        let submitMode = object["submitMode"] as? String ?? "none"
        append("Cách gửi form: \(submitMode)")

        if submitMode == "none" {
            return .failure("Đã điền xong nhưng không tìm thấy nút \"Đổi\" hoặc form để gửi. Hãy mở \"Trang web gốc\" để kiểm tra giao diện.")
        }

        submittedAt = Date()
        let outcome = await waitForResult()
        await refreshState()
        return outcome
    }

    // MARK: - Chờ kết quả

    @MainActor
    private func waitForResult() async -> ChangeOutcome {
        try? await Task.sleep(nanoseconds: 1_200_000_000)

        let deadline = Date().addingTimeInterval(18)
        var lastSnapshot = PageSnapshot(notices: [], body: "")

        while Date() < deadline {
            if !alertMessages.isEmpty {
                try? await Task.sleep(nanoseconds: 600_000_000)
                let text = alertMessages.joined(separator: "\n")
                append("window.alert: \(text)")
                return ChangeOutcome.classify(alertMessage: text)
            }

            let snapshot = await snapshotPage()
            if !snapshot.notices.isEmpty || !snapshot.body.isEmpty {
                lastSnapshot = snapshot
            }

            if let outcome = ChangeOutcome.classify(snapshot: snapshot) {
                append("Kết quả từ trang: \(outcome.message)")
                return outcome
            }

            try? await Task.sleep(nanoseconds: 500_000_000)
        }

        if !alertMessages.isEmpty {
            return ChangeOutcome.classify(alertMessage: alertMessages.joined(separator: "\n"))
        }
        if let outcome = ChangeOutcome.classify(snapshot: lastSnapshot) {
            return outcome
        }

        if lastSnapshot.body.isEmpty {
            return .info("Đã gửi yêu cầu nhưng trang chưa phản hồi. Hãy mở \"Trang web gốc\" để kiểm tra kết quả.")
        }
        return .info("Đã gửi yêu cầu đổi mật khẩu nhưng chưa thấy thông báo rõ ràng. Hãy mở \"Trang web gốc\" để kiểm tra.")
    }

    // MARK: - Cầu nối JavaScript

    @MainActor
    private func callAsyncJavaScript(_ body: String, arguments: [String: Any]) async -> Any? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Any?, Never>) in
            webView.callAsyncJavaScript(body, arguments: arguments, in: nil, in: .page) { result in
                switch result {
                case .success(let value):
                    continuation.resume(returning: value)
                case .failure(let error):
                    self.append("Lỗi JS: \(error.localizedDescription)")
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    @MainActor
    private func evaluate(_ script: String) async -> Any? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Any?, Never>) in
            webView.evaluateJavaScript(script) { value, error in
                if let error = error {
                    self.append("Lỗi JS: \(error.localizedDescription)")
                }
                continuation.resume(returning: value)
            }
        }
    }

    @MainActor
    private func snapshotPage() async -> PageSnapshot {
        let raw = await evaluate(InjectedScripts.snapshotScript)
        guard let json = raw as? String,
              let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return PageSnapshot(notices: [], body: "")
        }
        let notices = object["notices"] as? [String] ?? []
        let body = object["body"] as? String ?? ""
        return PageSnapshot(notices: notices, body: body)
    }

    @MainActor
    private func waitUntil(_ condition: @escaping () -> Bool, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return condition()
    }

    // MARK: - Trạng thái trang

    @MainActor
    func refreshState() async {
        guard webView.url != nil else {
            pageState = .failed("Chưa có trang nào được tải.")
            return
        }

        let raw = await evaluate(InjectedScripts.probeScript)
        guard let json = raw as? String,
              let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            pageState = .failed("Không đọc được trạng thái trang.")
            return
        }

        let foundUsername = object["username"] as? Bool ?? false
        let foundOld = object["old"] as? Bool ?? false
        let foundNew = object["new"] as? Bool ?? false
        let foundConfirm = object["confirm"] as? Bool ?? false
        let passwordCount = object["passwordCount"] as? Int ?? 0
        let hasLogout = object["hasLogout"] as? Bool ?? false
        let hasLoginText = object["hasLoginText"] as? Bool ?? false
        let currentURL = object["url"] as? String ?? ""

        append("Dò trang: user=\(foundUsername) old=\(foundOld) new=\(foundNew) confirm=\(foundConfirm) pass=\(passwordCount) logout=\(hasLogout) loginText=\(hasLoginText) url=\(currentURL)")

        if foundOld && foundNew && foundConfirm {
            pageState = .ready
        } else if passwordCount >= 3 {
            pageState = .ready
        } else if hasLoginText && passwordCount <= 1 {
            pageState = .needsLogin
        } else if hasLogout && passwordCount == 0 {
            pageState = .notFound
        } else {
            pageState = .notFound
        }
    }

    // MARK: - Log

    private func append(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        let line = "[\(formatter.string(from: Date()))] \(message)"
        DispatchQueue.main.async {
            self.log.append(line)
            if self.log.count > 80 {
                self.log.removeFirst(self.log.count - 80)
            }
        }
    }
}

// MARK: - WKNavigationDelegate

extension WebSession: WKNavigationDelegate {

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

        if Self.isAllowed(url) {
            decisionHandler(.allow)
            return
        }

        append("Chặn điều hướng ra ngoài: \(url.absoluteString)")
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if !isRunningChange {
            pageState = .loading
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if isRunningChange {
            append("Trang đã tải xong trong lúc đang xử lý đổi mật khẩu.")
            return
        }
        Task { @MainActor in
            await self.refreshState()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if isRunningChange { return }
        pageState = .failed(error.localizedDescription)
        append("Tải trang lỗi: \(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        if isRunningChange { return }
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        pageState = .failed(error.localizedDescription)
        append("Tải trang lỗi: \(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        append("WebContent bị dừng đột ngột, tải lại trang…")
        if !isRunningChange {
            loadPage()
        }
    }
}

// MARK: - WKUIDelegate

extension WebSession: WKUIDelegate {

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        alertMessages.append(message)
        append("window.alert: \(message)")
        DispatchQueue.main.async {
            completionHandler()
        }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        confirmMessages.append(message)
        append("window.confirm: \(message) → tự động OK")
        DispatchQueue.main.async {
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
