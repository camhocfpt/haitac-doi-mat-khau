# Đổi Mật Khẩu Hải Tặc Tí Hon (iOS, IPA unsigned)

Ứng dụng SwiftUI dùng `WKWebView` (dùng chung `WKWebsiteDataStore.default()`)
để tự động điền form đổi mật khẩu tại
`https://haitactihon.com/forum/change-password.html`.

## Cây thư mục

HaiTacDoiMatKhau/
├── project.yml
├── .github/workflows/build-ipa.yml
└── HaiTacDoiMatKhau/
├── HaiTacDoiMatKhauApp.swift
├── ContentView.swift
├── WebSession.swift
├── InjectedScripts.swift
├── WebViews.swift
├── BrowserSheet.swift
├── AccountStore.swift
├── KeychainStore.swift
├── Models.swift
├── Info.plist
└── Assets.xcassets/


## Cách hoạt động

1. `WebSession` tạo một `WKWebView` ẩn, nạp trang đổi mật khẩu, giới hạn
   điều hướng trong `haitactihon.com`.
2. Khi bấm **Đổi mật khẩu**, app kiểm tra dữ liệu, rồi tiêm JavaScript
   (`InjectedScripts.changeScript`) để:
   - Dò 4 ô input theo `placeholder`, `aria-label`, `<label>`, `name`, `id`,
     text gần đó, và fallback theo thứ tự `type="text"` + 3 `type="password"`.
   - Gán giá trị bằng native setter và bắn đủ `input`, `change`, `keyup`, `blur`.
   - Bấm nút có chữ **Đổi**, hoặc `requestSubmit()` / `submit()` form.
3. Kết quả được lấy từ `window.alert`/`window.confirm` (qua `WKUIDelegate`)
   và từ nội dung trang sau khi reload. App phân loại thành công/lỗi và hiển thị.
4. Nút **Mở trang web gốc** mở `WKWebView` thật để tự đăng nhập hoặc xem trực tiếp.

## Lưu ý về bảo mật

- Mật khẩu chỉ lưu trong **iOS Keychain** (`kSecClassGenericPassword`,
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
- `UserDefaults` không dùng cho mật khẩu. File `accounts.json` chỉ chứa username.
