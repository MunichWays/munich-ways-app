import UIKit
import Flutter

// UIScene lifecycle (#329). With scenes, iOS no longer calls
// application(_:open:options:), so GPX files arrive here and go to the AppDelegate.
// Other URLs stay with FlutterSceneDelegate, which forwards them to the plugins.
class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    // Cold start through "Open in MunichWays".
    connectionOptions.urlContexts.map(\.url).filter(AppDelegate.isGpx).forEach(openGpx)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    let gpx = URLContexts.filter { AppDelegate.isGpx($0.url) }
    gpx.forEach { openGpx($0.url) }
    let others = URLContexts.subtracting(gpx)
    if !others.isEmpty { super.scene(scene, openURLContexts: others) }
  }

  private func openGpx(_ url: URL) {
    (UIApplication.shared.delegate as? AppDelegate)?.openGpx(url)
  }
}
