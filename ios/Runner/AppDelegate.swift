import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    FileDownloads.shared.resume()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    FlutterMethodChannel(name: "bookshelf/files", binaryMessenger: engineBridge.applicationRegistrar.messenger())
      .setMethodCallHandler { call, result in FileDownloads.shared.handle(call, result) }
  }

  override func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    if identifier == FileDownloads.sessionId {
      FileDownloads.shared.finished = completionHandler
    } else {
      super.application(application, handleEventsForBackgroundURLSession: identifier, completionHandler: completionHandler)
    }
  }
}

/// A „bookshelf/files” csatorna iOS-megfelelője: nagy fájlok mentése háttérben is futó letöltéssel.
/// Az állapotkódok az Android DownloadManager kódjai, mert a Dart oldal azokat ismeri. Minden a fő szálon fut.
/// A fájlok a Fájlok appban is látszanak: Saját iPhone > MediaHub > Letöltések.
final class FileDownloads: NSObject, URLSessionDownloadDelegate {
  static let shared = FileDownloads()
  static let sessionId = "mediahub.files"
  private static let storeKey = "fileDownloads"

  private struct Entry: Codable {
    var name: String
    var status = 1  // 1 sorban, 2 fut, 8 kész, 16 hiba
    var reason = 0
    var done: Int64 = 0
    var total: Int64 = -1
  }

  var finished: (() -> Void)?
  private var entries: [Int: Entry] = [:]

  private lazy var session: URLSession = {
    let config = URLSessionConfiguration.background(withIdentifier: Self.sessionId)
    config.sessionSendsLaunchEvents = true
    return URLSession(configuration: config, delegate: self, delegateQueue: .main)
  }()

  private override init() {
    super.init()
    if let data = UserDefaults.standard.data(forKey: Self.storeKey),
      let saved = try? JSONDecoder().decode([Int: Entry].self, from: data) { entries = saved }
  }

  /// Az app újraindulásakor visszakapcsolódik a futó letöltésekhez.
  func resume() { _ = session }

  private func save() {
    if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: Self.storeKey) }
  }

  private func folder() throws -> URL {
    var url = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      .appendingPathComponent("Letöltések", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true  // a több GB-os fájlok ne menjenek az iCloud-mentésbe
    try? url.setResourceValues(values)
    return url
  }

  private func file(_ entry: Entry) -> URL? {
    guard entry.status == 8, let url = try? folder().appendingPathComponent(entry.name),
      FileManager.default.fileExists(atPath: url.path) else { return nil }
    return url
  }

  // MARK: Dart-hívások

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let id = (args["id"] as? NSNumber)?.intValue
    switch call.method {
    case "start":
      guard let text = args["url"] as? String, let url = URL(string: text), let name = args["name"] as? String else {
        return fail(result, "Hibás letöltési cím.")
      }
      result(start(url, name, args))
    case "status":
      let ids = (args["ids"] as? [NSNumber] ?? []).map { $0.intValue }
      result(ids.compactMap { id -> [String: Any]? in
        // A Fájlok appban törölt fájl úgy számít, mintha nem lenne mentve.
        guard let e = entries[id], e.status != 8 || file(e) != nil else { return nil }
        return ["id": id, "status": e.status, "reason": e.reason, "done": e.done, "total": e.total]
      })
    case "remove":
      if let id = id { remove(id) }
      result(nil)
    case "open", "share":
      guard let id = id, let e = entries[id], let url = file(e) else { return fail(result, "A fájl már nincs a telefonon.") }
      guard let top = topController() else { return fail(result, "A művelet nem sikerült.") }
      if call.method == "open" {
        let preview = UIDocumentInteractionController(url: url)
        preview.delegate = self
        interaction = preview
        if preview.presentPreview(animated: true) { return result(nil) }
        interaction = nil
      }
      // Amit az iOS nem tud megmutatni, azt a megosztási lap adja át egy másik appnak.
      let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
      sheet.popoverPresentationController?.sourceView = top.view
      sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
      sheet.popoverPresentationController?.permittedArrowDirections = []
      top.present(sheet, animated: true)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func fail(_ result: FlutterResult, _ message: String) { result(FlutterError(code: "failed", message: message, details: nil)) }

  private func start(_ url: URL, _ name: String, _ args: [String: Any]) -> Int {
    var request = URLRequest(url: url)
    for (k, v) in args["headers"] as? [String: String] ?? [:] { request.setValue(v, forHTTPHeaderField: k) }
    let mobile = args["mobile"] as? Bool ?? false
    request.allowsCellularAccess = mobile
    request.allowsExpensiveNetworkAccess = mobile
    // Saját, növekvő azonosító: a taskIdentifier munkamenetenként újraindulhat.
    let id = UserDefaults.standard.integer(forKey: "fileDownloadsLast") + 1
    UserDefaults.standard.set(id, forKey: "fileDownloadsLast")
    let task = session.downloadTask(with: request)
    task.taskDescription = String(id)
    entries[id] = Entry(name: name)
    save()
    task.resume()
    return id
  }

  private func remove(_ id: Int) {
    if let e = entries[id], let url = file(e) { try? FileManager.default.removeItem(at: url) }
    entries[id] = nil
    save()
    session.getAllTasks { tasks in tasks.filter { $0.taskDescription == String(id) }.forEach { $0.cancel() } }
  }

  // MARK: Letöltési események

  private func id(_ task: URLSessionTask) -> Int? { task.taskDescription.flatMap { Int($0) } }

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                  totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
    guard let id = id(downloadTask), entries[id] != nil else { return }
    entries[id]?.status = 2
    entries[id]?.done = totalBytesWritten
    entries[id]?.total = totalBytesExpectedToWrite
  }

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
    guard let id = id(downloadTask), var e = entries[id] else { return }
    let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
    if (200..<300).contains(code) {
      do {
        let dir = try folder()
        let base = (e.name as NSString).deletingPathExtension, ext = (e.name as NSString).pathExtension
        var name = e.name, n = 1
        while FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path) {
          name = ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)"
          n += 1
        }
        try FileManager.default.moveItem(at: location, to: dir.appendingPathComponent(name))
        e.name = name
        e.status = 8
        e.done = downloadTask.countOfBytesReceived
        e.total = e.done
      } catch {
        e.status = 16
        e.reason = Self.reason(error)
      }
    } else {
      e.status = 16
      e.reason = code
    }
    entries[id] = e
    save()
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard let error = error, let id = id(task), entries[id] != nil else { return }
    entries[id]?.status = 16
    entries[id]?.reason = Self.reason(error)
    save()
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    finished?()
    finished = nil
  }

  /// 1006 = nincs elég hely (az Android kódja), minden más általános hiba.
  private static func reason(_ error: Error) -> Int {
    var next: NSError? = error as NSError
    while let e = next {
      if e.domain == NSCocoaErrorDomain && e.code == NSFileWriteOutOfSpaceError { return 1006 }
      if e.domain == NSPOSIXErrorDomain && e.code == Int(ENOSPC) { return 1006 }
      next = e.userInfo[NSUnderlyingErrorKey] as? NSError
    }
    return 1000
  }

  // MARK: Megnyitás

  private var interaction: UIDocumentInteractionController?

  private func topController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
    var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }
}

extension FileDownloads: UIDocumentInteractionControllerDelegate {
  func documentInteractionControllerViewControllerForPreview(_ controller: UIDocumentInteractionController) -> UIViewController {
    topController() ?? UIViewController()
  }

  func documentInteractionControllerDidEndPreview(_ controller: UIDocumentInteractionController) { interaction = nil }
}
