import SwiftUI
import WebKit

/// Gắn WKWebView "ẩn" (đã được WebSession cấu hình sẵn) vào cây view
/// để JavaScript chạy ổn định như một trang thật.
struct HiddenWebHost: UIViewRepresentable {

    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 568))
        container.backgroundColor = .clear
        container.isUserInteractionEnabled = false

        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.frame = container.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(webView)

        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if webView.superview !== uiView {
            webView.removeFromSuperview()
            webView.frame = uiView.bounds
            uiView.addSubview(webView)
        }
    }
}

/// Hiển thị WKWebView "thật" cho sheet xem trang web gốc.
struct WebContainerView: UIViewRepresentable {

    @ObservedObject var controller: WebController

    func makeUIView(context: Context) -> WKWebView {
        controller.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // Không cần cập nhật gì thêm.
    }
}
