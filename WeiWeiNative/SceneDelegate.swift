import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let root: UIViewController = Session.shared.isLoggedIn ? MainViewController() : LoginViewController()
        let nav = UINavigationController(rootViewController: root)
        nav.setNavigationBarHidden(true, animated: false)
        window.rootViewController = nav
        window.overrideUserInterfaceStyle = AppearanceManager.current
        window.makeKeyAndVisible()

        URLCache.shared = URLCache(memoryCapacity: 32 * 1024 * 1024,
                                   diskCapacity: 256 * 1024 * 1024,
                                   diskPath: "http_cache")
        self.window = window
        AppState.shared.window = window
        PrefetchStore.warmUpIfNeeded()
    }
}
