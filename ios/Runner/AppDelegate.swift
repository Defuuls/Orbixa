import Flutter
import Photos
import Security
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let channelName = "com.orbixa/platform"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    excludeAppSupportFromBackup()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func excludeAppSupportFromBackup() {
    guard var appSupport = FileManager.default.urls(
      for: .applicationSupportDirectory,
      in: .userDomainMask
    ).first else { return }
    try? FileManager.default.createDirectory(
      at: appSupport,
      withIntermediateDirectories: true
    )
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? appSupport.setResourceValues(values)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "exportToGallery":
        guard let args = call.arguments as? [String: Any],
              let localPath = args["localPath"] as? String else {
          result(false)
          return
        }
        self?.exportToPhotos(localPath: localPath, result: result)
      case "saveSourceCredential":
        guard let args = call.arguments as? [String: Any],
              let sourceId = args["sourceId"] as? String,
              let secret = args["secret"] as? String else {
          result(nil)
          return
        }
        self?.saveKeychainSecret(sourceId: sourceId, secret: secret)
        result(nil)
      case "readSourceCredential":
        guard let args = call.arguments as? [String: Any],
              let sourceId = args["sourceId"] as? String else {
          result(nil)
          return
        }
        result(self?.readKeychainSecret(sourceId: sourceId))
      case "scheduleBackgroundDownload":
        guard let args = call.arguments as? [String: Any],
              let urlStr = args["url"] as? String,
              let url = URL(string: urlStr),
              url.scheme?.lowercased() == "https" else {
          result(false)
          return
        }
        let config = URLSessionConfiguration.background(withIdentifier: "com.orbixa.downloads")
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        let session = URLSession(configuration: config)
        session.downloadTask(with: url).resume()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func exportToPhotos(localPath: String, result: @escaping FlutterResult) {
    let url = URL(fileURLWithPath: localPath)
    guard FileManager.default.fileExists(atPath: localPath) else {
      result(false)
      return
    }
    PHPhotoLibrary.shared().performChanges({
      PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
    }) { success, _ in
      DispatchQueue.main.async {
        result(success)
      }
    }
  }

  private func saveKeychainSecret(sourceId: String, secret: String) {
    let data = Data(secret.utf8)
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.orbixa.credentials",
      kSecAttrAccount as String: sourceId,
    ]
    SecItemDelete(query as CFDictionary)
    var addQuery = query
    addQuery[kSecValueData as String] = data
    addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    SecItemAdd(addQuery as CFDictionary, nil)
  }

  private func readKeychainSecret(sourceId: String) -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.orbixa.credentials",
      kSecAttrAccount as String: sourceId,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    guard status == errSecSuccess, let data = item as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }
}
