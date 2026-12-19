import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static let permissionsChannelName = "com.neapu.music/platform_permissions"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    excludeCacheDirectoriesFromBackup()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: Self.permissionsChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "isLocalNetworkPermissionRequired":
        result(false)
      case "isLocalNetworkPermissionGranted",
           "requestLocalNetworkPermission",
           "ensureNotificationPermission":
        result(true)
      case "openAppSettings":
        DispatchQueue.main.async {
          guard let url = URL(string: UIApplication.openSettingsURLString) else {
            result(false)
            return
          }
          UIApplication.shared.open(url, options: [:]) { success in
            result(success)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Exclude locally cached music tracks and covers from iCloud Backup per Apple guidelines.
  private func excludeCacheDirectoriesFromBackup() {
    let fileManager = FileManager.default
    guard let documentsUrl = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
      return
    }
    for subDir in ["tracks", "covers"] {
      var dirUrl = documentsUrl.appendingPathComponent(subDir, isDirectory: true)
      if !fileManager.fileExists(atPath: dirUrl.path) {
        try? fileManager.createDirectory(at: dirUrl, withIntermediateDirectories: true)
      }
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try? dirUrl.setResourceValues(values)
    }
  }
}
