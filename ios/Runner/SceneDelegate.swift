import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private var grace = UIBackgroundTaskIdentifier.invalid

  /// A little extra time after leaving, so an automatic backup can finish.
  override func sceneDidEnterBackground(_ scene: UIScene) {
    super.sceneDidEnterBackground(scene)
    endGrace()
    grace = UIApplication.shared.beginBackgroundTask { [weak self] in self?.endGrace() }
    let mine = grace
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
      if self?.grace == mine { self?.endGrace() }
    }
  }

  override func sceneWillEnterForeground(_ scene: UIScene) {
    super.sceneWillEnterForeground(scene)
    endGrace()
  }

  private func endGrace() {
    guard grace != .invalid else { return }
    UIApplication.shared.endBackgroundTask(grace)
    grace = .invalid
  }

  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    connectionOptions.urlContexts.forEach { IncomingBridge.receive(url: $0.url) }
    if let shortcut = connectionOptions.shortcutItem {
      IncomingBridge.receive(shortcut: shortcut)
    }
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    URLContexts.forEach { IncomingBridge.receive(url: $0.url) }
  }

  override func windowScene(
    _ windowScene: UIWindowScene,
    performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) {
    IncomingBridge.receive(shortcut: shortcutItem)
    completionHandler(true)
  }
}
