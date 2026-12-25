import Flutter
import Photos
import Security
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private let channelName = "com.orbixa/platform"
  private let downloadBookmarkKey = "orbixa_custom_download_bookmark"
  private var pendingPickResult: FlutterResult?
  private var pendingImportResult: FlutterResult?
  private var pendingExportResult: FlutterResult?
  private var documentPickerMode: DocumentPickerMode = .folder

  private enum DocumentPickerMode {
    case folder
    case importText
  }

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
    PencilBridge.shared.start(messenger: engineBridge.applicationRegistrar.messenger())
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
      case "pickDownloadLocation":
        self?.presentFolderPicker(result: result)
      case "exportTextFile":
        guard let args = call.arguments as? [String: Any],
              let filename = args["filename"] as? String,
              let contents = args["contents"] as? String else {
          result("failed")
          return
        }
        self?.shareTextFile(filename: filename, contents: contents, result: result)
      case "importTextFile":
        self?.presentTextFileImporter(result: result)
      case "saveToCustomLocation":
        guard let args = call.arguments as? [String: Any],
              let localPath = args["localPath"] as? String,
              let filename = args["filename"] as? String,
              let destinationUri = args["destinationUri"] as? String else {
          result(false)
          return
        }
        let ok = self?.saveFileToCustomFolder(
          localPath: localPath,
          filename: filename,
          destinationPath: destinationUri
        ) ?? false
        result(ok)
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
      case "getAppVersion":
        let info = Bundle.main.infoDictionary
        let shortVersion = (info?["CFBundleShortVersionString"] as? String) ?? ""
        let buildNumber = (info?["CFBundleVersion"] as? String) ?? ""
        if shortVersion.isEmpty && buildNumber.isEmpty {
          result(nil)
        } else if buildNumber.isEmpty {
          result(shortVersion)
        } else {
          result("\(shortVersion)+\(buildNumber)")
        }
      case "shareLink":
        guard let args = call.arguments as? [String: Any],
              let rawUrl = args["url"] as? String,
              let url = URL(string: rawUrl) else {
          result(false)
          return
        }
        self?.shareLink(url, result: result)
      case "openExternalUrl":
        guard let args = call.arguments as? [String: Any],
              let rawUrl = args["url"] as? String,
              let url = URL(string: rawUrl),
              let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http") else {
          result(false)
          return
        }
        DispatchQueue.main.async {
          UIApplication.shared.open(url, options: [:]) { success in
            result(success)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func presentFolderPicker(result: @escaping FlutterResult) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(nil)
        return
      }
      if let previous = self.pendingPickResult {
        previous(nil)
        self.pendingPickResult = nil
      }
      guard let presenter = self.topViewController() else {
        result(nil)
        return
      }
      self.documentPickerMode = .folder
      self.pendingPickResult = result
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
      picker.delegate = self
      picker.allowsMultipleSelection = false
      presenter.present(picker, animated: true)
    }
  }

  private func presentTextFileImporter(result: @escaping FlutterResult) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result(nil)
        return
      }
      if let previous = self.pendingImportResult {
        previous(nil)
        self.pendingImportResult = nil
      }
      guard let presenter = self.topViewController() else {
        result(nil)
        return
      }
      self.documentPickerMode = .importText
      self.pendingImportResult = result
      var types: [UTType] = [.json, .plainText, .data]
      if let json = UTType(filenameExtension: "json") {
        types.insert(json, at: 0)
      }
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
      picker.delegate = self
      picker.allowsMultipleSelection = false
      presenter.present(picker, animated: true)
    }
  }

  private func shareTextFile(
    filename: String,
    contents: String,
    result: @escaping FlutterResult
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        result("failed")
        return
      }
      guard let presenter = self.topViewController() else {
        result("failed")
        return
      }
      let safeName = URL(fileURLWithPath: filename).lastPathComponent
      let baseName = safeName.isEmpty ? "orbixa-vault.json" : safeName
      let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(baseName)
      do {
        if FileManager.default.fileExists(atPath: tempURL.path) {
          try FileManager.default.removeItem(at: tempURL)
        }
        try contents.write(to: tempURL, atomically: true, encoding: .utf8)
      } catch {
        result("failed")
        return
      }
      if let previous = self.pendingExportResult {
        previous("cancelled")
        self.pendingExportResult = nil
      }
      self.pendingExportResult = result
      let activity = UIActivityViewController(activityItems: [tempURL], applicationActivities: nil)
      activity.completionWithItemsHandler = { [weak self] _, completed, _, _ in
        let callback = self?.pendingExportResult
        self?.pendingExportResult = nil
        callback?(completed ? "shared" : "cancelled")
      }
      self.presentShareSheet(activity, from: presenter)
    }
  }

  private func shareLink(_ url: URL, result: @escaping FlutterResult) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, let presenter = self.topViewController() else {
        result(false)
        return
      }
      let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
      self.presentShareSheet(activity, from: presenter)
      result(true)
    }
  }

  /// iPad shows the sheet as a popover and crashes when it has no anchor.
  private func presentShareSheet(
    _ activity: UIActivityViewController,
    from presenter: UIViewController
  ) {
    if let popover = activity.popoverPresentationController {
      popover.sourceView = presenter.view
      popover.sourceRect = CGRect(
        x: presenter.view.bounds.midX,
        y: presenter.view.bounds.midY,
        width: 1,
        height: 1
      )
      popover.permittedArrowDirections = []
    }
    presenter.present(activity, animated: true)
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let root = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow })?.rootViewController
      ?? window?.rootViewController
    var current = root
    while let presented = current?.presentedViewController {
      current = presented
    }
    return current
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    switch documentPickerMode {
    case .importText:
      let callback = pendingImportResult
      pendingImportResult = nil
      guard let url = urls.first else {
        callback?(nil)
        return
      }
      let accessed = url.startAccessingSecurityScopedResource()
      defer {
        if accessed { url.stopAccessingSecurityScopedResource() }
      }
      callback?(try? String(contentsOf: url, encoding: .utf8))
    case .folder:
      let callback = pendingPickResult
      pendingPickResult = nil
      guard let url = urls.first else {
        callback?(nil)
        return
      }
      let accessed = url.startAccessingSecurityScopedResource()
      defer {
        if accessed { url.stopAccessingSecurityScopedResource() }
      }
      if let bookmark = try? url.bookmarkData(
        options: .minimalBookmark,
        includingResourceValuesForKeys: nil,
        relativeTo: nil
      ) {
        UserDefaults.standard.set(bookmark, forKey: downloadBookmarkKey)
      }
      let label = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
      callback?(["uri": url.path, "label": label])
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    switch documentPickerMode {
    case .importText:
      let callback = pendingImportResult
      pendingImportResult = nil
      callback?(nil)
    case .folder:
      let callback = pendingPickResult
      pendingPickResult = nil
      callback?(nil)
    }
  }

  private func saveFileToCustomFolder(
    localPath: String,
    filename: String,
    destinationPath: String
  ) -> Bool {
    guard isPathInsideAppSandbox(localPath),
          FileManager.default.fileExists(atPath: localPath) else {
      return false
    }

    var folderURL = URL(fileURLWithPath: destinationPath, isDirectory: true)
    if let bookmarkData = UserDefaults.standard.data(forKey: downloadBookmarkKey) {
      var isStale = false
      if let resolved = try? URL(
        resolvingBookmarkData: bookmarkData,
        bookmarkDataIsStale: &isStale
      ) {
        folderURL = resolved
        if isStale,
           let refreshed = try? resolved.bookmarkData(
             options: .minimalBookmark,
             includingResourceValuesForKeys: nil,
             relativeTo: nil
           ) {
          UserDefaults.standard.set(refreshed, forKey: downloadBookmarkKey)
        }
      }
    }

    let accessed = folderURL.startAccessingSecurityScopedResource()
    defer {
      if accessed { folderURL.stopAccessingSecurityScopedResource() }
    }

    let sourceURL = URL(fileURLWithPath: localPath)
    let sanitizedName = URL(fileURLWithPath: filename).lastPathComponent
    let baseName = sanitizedName.isEmpty ? sourceURL.lastPathComponent : sanitizedName
    var targetURL = folderURL.appendingPathComponent(baseName)
    let fm = FileManager.default
    if fm.fileExists(atPath: targetURL.path) {
      let stem = targetURL.deletingPathExtension().lastPathComponent
      let ext = targetURL.pathExtension
      var counter = 1
      while fm.fileExists(atPath: targetURL.path) && counter < 1000 {
        let candidate = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
        targetURL = folderURL.appendingPathComponent(candidate)
        counter += 1
      }
    }

    do {
      try fm.copyItem(at: sourceURL, to: targetURL)
      return true
    } catch {
      return false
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
    let performExport = {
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

    let status: PHAuthorizationStatus
    if #available(iOS 14, *) {
      status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
    } else {
      status = PHPhotoLibrary.authorizationStatus()
    }

    if status == .authorized || status == .limited {
      performExport()
    } else if status == .notDetermined {
      if #available(iOS 14, *) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { newStatus in
          if newStatus == .authorized || newStatus == .limited {
            performExport()
          } else {
            DispatchQueue.main.async { result(false) }
          }
        }
      } else {
        PHPhotoLibrary.requestAuthorization { newStatus in
          if newStatus == .authorized {
            performExport()
          } else {
            DispatchQueue.main.async { result(false) }
          }
        }
      }
    } else {
      result(false)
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
