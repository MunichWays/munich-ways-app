import UIKit
import Flutter

// UIScene lifecycle (#329): builds with the iOS 27 SDK crash on launch without it.
// The window and its FlutterViewController belong to the scene (SceneDelegate), so
// plugins and the route channel are set up on the implicit engine instead of
// window?.rootViewController, which is nil here.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var routeChannel: FlutterMethodChannel?
  private var pendingRoute: Any?
  private var routeClientReady = false

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    routeChannel = FlutterMethodChannel(
      name: "com.munichways/route_transfer",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    routeChannel?.setMethodCallHandler { [weak self] call, result in
      guard call.method == "initialGpx" else { result(FlutterMethodNotImplemented); return }
      self?.routeClientReady = true
      result(self?.pendingRoute)
      self?.pendingRoute = nil
    }
  }

  /// A GPX file opened with "Open in MunichWays". The SceneDelegate passes it on,
  /// both on a cold start and while the app is running.
  func openGpx(_ url: URL) {
    let scoped = url.startAccessingSecurityScopedResource()
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let value: Any
      do {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let size = attrs[.size] as? NSNumber, size.intValue <= 4 * 1024 * 1024 else {
          throw NSError(domain: "GPX", code: 1)
        }
        let data = try Data(contentsOf: url)
        guard data.count <= 4 * 1024 * 1024 else { throw NSError(domain: "GPX", code: 1) }
        value = FlutterStandardTypedData(bytes: data)
      } catch { value = "GPX could not be opened (maximum 4 MB)" }
      DispatchQueue.main.async {
        if self?.routeClientReady == true { self?.routeChannel?.invokeMethod("gpx", arguments: value) }
        else { self?.pendingRoute = value }
      }
    }
  }

  static func isGpx(_ url: URL) -> Bool {
    url.isFileURL && url.pathExtension.lowercased() == "gpx"
  }
}
