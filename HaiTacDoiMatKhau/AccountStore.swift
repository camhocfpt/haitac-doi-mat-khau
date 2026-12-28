import Foundation
import Combine

/// Quản lý danh sách tài khoản.
/// - Username + metadata: file JSON trong Documents (không phải mật khẩu).
/// - Mật khẩu: CHỈ lưu trong Keychain, khoá theo id tài khoản.
final class AccountStore: ObservableObject {

    @Published private(set) var accounts: [SavedAccount] = []
    @Published var keychainError: String?

    private let fileURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init() {
        let manager = FileManager.default
        let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? manager.temporaryDirectory
        fileURL = documents.appendingPathComponent("accounts.json")

        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601

        load()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            accounts = []
            return
        }
        accounts = (try? decoder.decode([SavedAccount].self, from: data)) ?? []
        sortAccounts()
    }

    private func persist() {
        guard let data = try? encoder.encode(accounts) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }

    private func sortAccounts() {
        accounts.sort { $0.lastUsedAt > $1.lastUsedAt }
    }

    private func key(for id: UUID) -> String {
        "pw.\(id.uuidString)"
    }

    // MARK: - API

    @discardableResult
    func upsert(username: String, password: String?) -> SavedAccount {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)

        if let index = accounts.firstIndex(where: {
            $0.username.caseInsensitiveCompare(name) == .orderedSame
        }) {
            accounts[index].lastUsedAt = Date()
            let account = accounts[index]
            if let password = password, !password.isEmpty {
                storePassword(password, for: account)
            }
            sortAccounts()
            persist()
            return account
        }

        let account = SavedAccount(username: name)
        accounts.append(account)
        if let password = password, !password.isEmpty {
            storePassword(password, for: account)
        }
        sortAccounts()
        persist()
        return account
    }

    func updatePassword(_ password: String, for account: SavedAccount) {
        storePassword(password, for: account)
        markUsed(account)
    }

    func password(for account: SavedAccount) -> String? {
        do {
            let value = try KeychainStore.get(key(for: account.id))
            keychainError = nil
            return value
        } catch {
            keychainError = "Không đọc được Keychain: \(error.localizedDescription)"
            return nil
        }
    }

    func markUsed(_ account: SavedAccount) {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        accounts[index].lastUsedAt = Date()
        sortAccounts()
        persist()
    }

    func delete(_ account: SavedAccount) {
        accounts.removeAll { $0.id == account.id }
        do {
            try KeychainStore.delete(key(for: account.id))
            keychainError = nil
        } catch {
            keychainError = "Không xoá được mật khẩu khỏi Keychain: \(error.localizedDescription)"
        }
        persist()
    }

    // MARK: - Private

    private func storePassword(_ password: String, for account: SavedAccount) {
        do {
            try KeychainStore.set(password, for: key(for: account.id))
            keychainError = nil
        } catch {
            keychainError = "Không lưu được mật khẩu vào Keychain: \(error.localizedDescription)"
        }
    }
}
