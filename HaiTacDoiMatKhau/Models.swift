import Foundation
import SwiftUI

// MARK: - Tài khoản đã lưu (chỉ lưu username; mật khẩu nằm trong Keychain)

struct SavedAccount: Identifiable, Codable, Hashable {
    let id: UUID
    var username: String
    var createdAt: Date
    var lastUsedAt: Date

    init(id: UUID = UUID(),
         username: String,
         createdAt: Date = Date(),
         lastUsedAt: Date = Date()) {
        self.id = id
        self.username = username
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
    }
}

// MARK: - Dữ liệu người dùng nhập ở màn hình chính

struct ChangePasswordInput {
    var username: String
    var oldPassword: String
    var newPassword: String
    var confirmPassword: String

    var trimmedUsername: String {
        username.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Trả về thông báo lỗi đầu tiên, hoặc `nil` nếu hợp lệ.
    var validationError: String? {
        if trimmedUsername.isEmpty {
            return "Vui lòng nhập Tên Tài Khoản."
        }
        if oldPassword.isEmpty {
            return "Vui lòng nhập Mật khẩu cũ."
        }
        if newPassword.isEmpty {
            return "Vui lòng nhập Mật khẩu mới."
        }
        if confirmPassword.isEmpty {
            return "Vui lòng nhập lại Mật khẩu mới."
        }
        if newPassword != confirmPassword {
            return "Mật khẩu mới và ô \"Nhập lại mật khẩu mới\" không khớp nhau."
        }
        if newPassword == oldPassword {
            return "Mật khẩu mới phải khác Mật khẩu cũ."
        }
        return nil
    }
}

// MARK: - Kết quả hiển thị trên màn hình

enum ChangeOutcome: Equatable {
    case success(String)
    case failure(String)
    case info(String)

    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }

    var message: String {
        switch self {
        case .success(let text), .failure(let text), .info(let text):
            return text
        }
    }

    var title: String {
        switch self {
        case .success: return "Đổi mật khẩu thành công"
        case .failure: return "Không đổi được mật khẩu"
        case .info:    return "Thông báo"
        }
    }

    var symbolName: String {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .failure: return "exclamationmark.triangle.fill"
        case .info:    return "info.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .success: return .green
        case .failure: return .red
        case .info:    return .orange
        }
    }
}

// MARK: - Ảnh chụp nội dung trang sau khi gửi form

struct PageSnapshot {
    var notices: [String]
    var body: String
}

// MARK: - Phân loại thông báo của trang web

extension ChangeOutcome {

    /// Phân loại text lấy từ `window.alert`.
    static func classify(alertMessage text: String) -> ChangeOutcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .info("Trang không trả về nội dung thông báo.")
        }
        if let outcome = classify(text: trimmed, allowGenericError: true) {
            return outcome
        }
        if trimmed.contains("?") {
            return .info(trimmed)
        }
        return .failure(trimmed)
    }

    /// Phân loại nội dung trang sau khi reload / trả kết quả.
    static func classify(snapshot: PageSnapshot) -> ChangeOutcome? {
        for notice in snapshot.notices {
            if let outcome = classify(text: notice, allowGenericError: true) {
                return outcome
            }
        }
        let lines = snapshot.body.components(separatedBy: .newlines)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.count > 150 { continue }
            if let outcome = classify(text: line, allowGenericError: false) {
                return outcome
            }
        }
        return nil
    }

    static func classify(text: String, allowGenericError: Bool) -> ChangeOutcome? {
        let lower = text.lowercased()

        // Kiểm tra lỗi trước để "không thành công" không bị nhận nhầm là "thành công".
        let failurePhrases = [
            "không thành công", "khong thanh cong",
            "thất bại", "that bai",
            "không đúng", "khong dung",
            "sai mật khẩu", "sai mat khau",
            "mật khẩu cũ không", "mat khau cu khong",
            "không chính xác", "khong chinh xac",
            "không khớp", "khong khop",
            "không tồn tại", "khong ton tai",
            "không tìm thấy", "khong tim thay",
            "chưa đúng", "chua dung",
            "bị khóa", "bi khoa",
            "incorrect", "invalid", "wrong password"
        ]
        for phrase in failurePhrases where lower.contains(phrase) {
            return .failure(text)
        }

        if allowGenericError {
            for phrase in ["lỗi", "loi", "error", "failed", "fail"] where lower.contains(phrase) {
                return .failure(text)
            }
        }

        let successPhrases = [
            "thành công", "thanh cong",
            "đã đổi", "da doi",
            "đổi thành công", "doi thanh cong",
            "cập nhật thành công", "cap nhat thanh cong",
            "đã cập nhật", "da cap nhat",
            "hoàn tất", "hoan tat",
            "success"
        ]
        for phrase in successPhrases where lower.contains(phrase) {
            return .success(text)
        }

        return nil
    }
}
