import SwiftUI

@main
struct HaiTacDoiMatKhauApp: App {

    @StateObject private var accounts = AccountStore()
    @StateObject private var session = WebSession()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(accounts)
                .environmentObject(session)
                .preferredColorScheme(nil) // theo hệ thống: hỗ trợ Dark Mode
        }
    }
}
