import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        AppState.shared.ws.addListener(AppState.shared.callCenter)
        if Session.shared.isLoggedIn {
            AppState.shared.afterLogin()
        }
        return true
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        ImageLoader.shared.clear()
        URLCache.shared.removeAllCachedResponses()
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }
}
