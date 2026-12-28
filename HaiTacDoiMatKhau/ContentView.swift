import SwiftUI

struct ContentView: View {

    @EnvironmentObject private var accounts: AccountStore
    @EnvironmentObject private var session: WebSession

    @State private var username: String = ""
    @State private var oldPassword: String = ""
    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""
    @State private var showPasswords: Bool = false
    @State private var saveAccount: Bool = false
    @State private var outcome: ChangeOutcome?
    @State private var showBrowser: Bool = false
    @State private var showLog: Bool = false
    @State private var didPrefill: Bool = false

    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case username
        case oldPassword
        case newPassword
        case confirmPassword
    }

    // MARK: - Body

    var body: some View {
        NavigationView {
            ZStack {
                Color(uiColor: .systemGroupedBackground)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        headerView
                        statusBarView
                        formCardView
                        primaryButtonView
                        resultView
                        webButtonsView
                        accountSectionView
                        logView
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Đổi mật khẩu")
            .navigationBarTitleDisplayMode(.inline)
            .background(
                HiddenWebHost(webView: session.webView)
                    .frame(width: 320, height: 568)
                    .opacity(0.02)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            )
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Xong") { focusedField = nil }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .sheet(isPresented: $showBrowser) {
            BrowserSheet()
                .environmentObject(session)
        }
        .task {
            session.loadPage()
        }
        .onAppear(perform: prefillIfNeeded)
    }

    // MARK: - Header

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Hải Tặc Tí Hon")
                .font(.title2.weight(.bold))
            Text("Tự động điền form tại haitactihon.com/forum/change-password.html")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Thanh trạng thái nhỏ

    private var statusBarView: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(statusColor)
                .frame(width: 9, height: 9)

            Text(session.pageState.statusText)
                .font(.footnote.weight(.medium))
                .foregroundColor(.primary)

            Spacer(minLength: 0)

            Button {
                session.reload()
            } label: {
                Label("Tải lại", systemImage: "arrow.clockwise")
                    .font(.footnote.weight(.semibold))
            }
            .disabled(session.isBusy)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    private var statusColor: Color {
        switch session.pageState {
        case .ready:       return .green
        case .loading:     return .orange
        case .needsLogin:  return .red
        case .notFound:    return .orange
        case .failed:      return .red
        case .idle:        return .gray
        }
    }

    // MARK: - Form

    private var formCardView: some View {
        VStack(alignment: .leading, spacing: 14) {
            fieldLabel("Tên Tài Khoản")
            inputContainer {
                TextField("Tên Tài Khoản", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .focused($focusedField, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .oldPassword }
            }

            fieldLabel("Mật khẩu cũ")
            inputContainer {
                passwordField(text: $oldPassword, placeholder: "Mật khẩu cũ", field: .oldPassword)
            }

            fieldLabel("Mật khẩu mới")
            inputContainer {
                passwordField(text: $newPassword, placeholder: "Mật khẩu mới", field: .newPassword)
            }

            fieldLabel("Nhập lại mật khẩu mới")
            inputContainer {
                passwordField(text: $confirmPassword, placeholder: "Nhập lại mật khẩu mới", field: .confirmPassword)
            }

            Toggle(isOn: $showPasswords) {
                Text("Hiện mật khẩu")
                    .font(.footnote)
            }
            .toggleStyle(SwitchToggleStyle())
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundColor(.secondary)
    }

    private func inputContainer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(.body)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(uiColor: .systemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color(uiColor: .separator).opacity(0.6), lineWidth: 0.8)
            )
    }

    @ViewBuilder
    private func passwordField(text: Binding<String>, placeholder: String, field: Field) -> some View {
        Group {
            if showPasswords {
                TextField(placeholder, text: text)
            } else {
                SecureField(placeholder, text: text)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled(true)
        .focused($focusedField, equals: field)
        .submitLabel(field == .confirmPassword ? .done : .next)
        .onSubmit {
            switch field {
            case .oldPassword:
                focusedField = .newPassword
            case .newPassword:
                focusedField = .confirmPassword
            case .confirmPassword:
                focusedField = nil
            default:
                focusedField = nil
            }
        }
    }

    // MARK: - Nút đổi mật khẩu

    private var primaryButtonView: some View {
        Button(action: submit) {
            HStack(spacing: 8) {
                if session.isBusy {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                }
                Text(session.isBusy ? "Đang đổi mật khẩu…" : "Đổi mật khẩu")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(session.isBusy ? Color.accentColor.opacity(0.55) : Color.accentColor)
            )
            .foregroundColor(.white)
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(session.isBusy)
    }

    // MARK: - Vùng kết quả

    @ViewBuilder
    private var resultView: some View {
        if let outcome = outcome {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: outcome.symbolName)
                    .font(.title3)
                    .foregroundColor(outcome.tint)

                VStack(alignment: .leading, spacing: 4) {
                    Text(outcome.title)
                        .font(.subheadline.weight(.semibold))
                    Text(outcome.message)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(outcome.tint.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(outcome.tint.opacity(0.3), lineWidth: 1)
            )
        }
    }

    // MARK: - Nút phụ

    private var webButtonsView: some View {
        HStack(spacing: 12) {
            Button {
                showBrowser = true
            } label: {
                Label("Mở trang web gốc", systemImage: "safari")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(session.isBusy)

            Button {
                session.reload()
            } label: {
                Label("Tải lại trang", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    )
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(session.isBusy)
        }
    }

    // MARK: - Khu vực lưu tài khoản

    private var accountSectionView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $saveAccount) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lưu tài khoản để dùng nhanh")
                        .font(.footnote.weight(.semibold))
                    Text("Mật khẩu chỉ được lưu trong iOS Keychain")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .toggleStyle(SwitchToggleStyle())

            if let error = accounts.keychainError {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
            }

            if !accounts.accounts.isEmpty {
                Text("Tài khoản đã lưu")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(accounts.accounts) { account in
                            accountChip(account)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    private func accountChip(_ account: SavedAccount) -> some View {
        Button {
            fill(account)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "person.fill")
                    .font(.caption)
                Text(account.username)
                    .font(.footnote.weight(.medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                Capsule(style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemFill))
            )
            .foregroundColor(.primary)
        }
        .buttonStyle(PlainButtonStyle())
        .contextMenu {
            Button(role: .destructive) {
                accounts.delete(account)
            } label: {
                Label("Xóa tài khoản", systemImage: "trash")
            }
        }
    }

    // MARK: - Nhật ký hoạt động

    private var logView: some View {
        DisclosureGroup(isExpanded: $showLog) {
            VStack(alignment: .leading, spacing: 4) {
                if session.log.isEmpty {
                    Text("Chưa có hoạt động.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(Array(session.log.suffix(12).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption.monospaced())
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.top, 8)
        } label: {
            Text("Nhật ký hoạt động")
                .font(.footnote.weight(.semibold))
                .foregroundColor(.secondary)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }

    // MARK: - Hành động

    private func prefillIfNeeded() {
        guard !didPrefill else { return }
        didPrefill = true

        guard let last = accounts.accounts.first else { return }
        username = last.username
        saveAccount = true
        if let stored = accounts.password(for: last) {
            oldPassword = stored
        }
    }

    private func fill(_ account: SavedAccount) {
        username = account.username
        saveAccount = true
        if let stored = accounts.password(for: account) {
            oldPassword = stored
        } else {
            oldPassword = ""
        }
        accounts.markUsed(account)
        outcome = nil
    }

    private func submit() {
        focusedField = nil

        let input = ChangePasswordInput(
            username: username,
            oldPassword: oldPassword,
            newPassword: newPassword,
            confirmPassword: confirmPassword
        )

        if let error = input.validationError {
            outcome = .failure(error)
            return
        }

        outcome = nil

        Task { @MainActor in
            let result = await session.changePassword(input)
            outcome = result

            if result.isSuccess {
                if saveAccount {
                    let account = accounts.upsert(
                        username: input.trimmedUsername,
                        password: input.oldPassword
                    )
                    accounts.updatePassword(input.newPassword, for: account)
                }
                // Mật khẩu vừa đổi trở thành "mật khẩu cũ" cho lần sau.
                oldPassword = input.newPassword
                newPassword = ""
                confirmPassword = ""
            } else if saveAccount {
                _ = accounts.upsert(
                    username: input.trimmedUsername,
                    password: input.oldPassword
                )
            }
        }
    }
}

#if DEBUG
struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
            .environmentObject(AccountStore())
            .environmentObject(WebSession())
    }
}
#endif
