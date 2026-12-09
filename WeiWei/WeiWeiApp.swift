import SwiftUI

@main
struct WeiWeiApp: App {
    var body: some Scene {
        WindowGroup {
            WebShellView()
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .preferredColorScheme(.light)
        }
    }
}
