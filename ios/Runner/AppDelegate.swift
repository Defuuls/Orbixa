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
        let mimeType = (args["mimeType"] as? String) ?? "application/octet-stream"
        self?.exportToPhotos(localPath: localPath, mimeType: mimeType, result: result)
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
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func isPathInsideAppSandbox(_ path: String) -> Bool {
    let resolved = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
    let fm = FileManager.default
    let roots = [
      fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
      fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
      URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
    ].compactMap { $0?.standardizedFileURL.resolvingSymlinksInPath().path }
    return roots.contains { resolved.hasPrefix($0 + "/") }
  }

  private func exportToPhotos(localPath: String, mimeType: String, result: @escaping FlutterResult) {
    let url = URL(fileURLWithPath: localPath)
    guard isPathInsideAppSandbox(localPath),
          FileManager.default.fileExists(atPath: localPath) else {
      result(false)
      return
    }
    let isVideo = mimeType.lowercased().hasPrefix("video/")
    PHPhotoLibrary.shared().performChanges({
      if isVideo {
        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
      } else {
        PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
      }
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
