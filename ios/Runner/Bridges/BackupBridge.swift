import Flutter
import UIKit
import UniformTypeIdentifiers

/// Automatic backups to a folder the user picks in Files: on the iPhone, in
/// iCloud Drive or in any app that offers folders. The "uri" handed to Dart is
/// a security-scoped bookmark, so access survives restarts.
final class BackupBridge: NSObject, UIDocumentPickerDelegate {
  private static let shared = BackupBridge()
  private let worker = DispatchQueue(label: "gymmane.backup", qos: .utility)
  private var pending: FlutterResult?

  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "gymmane/backup", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in shared.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let bookmark = args["uri"] as? String ?? ""
    let name = args["name"] as? String ?? ""
    let path = args["path"] as? String ?? ""
    let prefix = args["prefix"] as? String ?? ""
    switch call.method {
    case "pick":
      pick(result)
    case "check":
      run(result, bookmark, fallback: false) { folder in
        (try? folder.checkResourceIsReachable()) == true
      }
    case "write":
      let keep = max(args["keep"] as? Int ?? 5, 1)
      run(result, bookmark, fallback: false) { folder in
        guard !name.isEmpty, Self.copy(from: URL(fileURLWithPath: path), to: folder.appendingPathComponent(name))
        else { return false }
        if !prefix.isEmpty { Self.prune(folder, prefix: prefix, keep: keep) }
        return true
      }
    case "list":
      run(result, bookmark, fallback: [String]()) { folder in Self.names(in: folder, prefix: prefix) }
    case "read":
      run(result, bookmark, fallback: false) { folder in
        guard Self.names(in: folder, prefix: name).contains(name) else { return false }
        return Self.copy(from: folder.appendingPathComponent(name), to: URL(fileURLWithPath: path))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func pick(_ result: @escaping FlutterResult) {
    pending?(nil)
    pending = nil
    guard let host = Presenter.top() else {
      result(nil)
      return
    }
    pending = result
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    picker.delegate = self
    picker.allowsMultipleSelection = false
    host.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let result = pending else { return }
    pending = nil
    guard let folder = urls.first else {
      result(nil)
      return
    }
    let scoped = folder.startAccessingSecurityScopedResource()
    defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
    guard let bookmark = try? folder.bookmarkData() else {
      result(nil)
      return
    }
    let label = (try? folder.resourceValues(forKeys: [.localizedNameKey]))?.localizedName ?? folder.lastPathComponent
    result(["uri": bookmark.base64EncodedString(), "name": label])
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pending?(nil)
    pending = nil
  }

  private func run<T>(
    _ result: @escaping FlutterResult,
    _ bookmark: String,
    fallback: T,
    _ job: @escaping (URL) -> T
  ) {
    worker.async {
      var value = fallback
      var stale = false
      if let data = Data(base64Encoded: bookmark),
         let folder = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) {
        let scoped = folder.startAccessingSecurityScopedResource()
        value = job(folder)
        if scoped { folder.stopAccessingSecurityScopedResource() }
      }
      DispatchQueue.main.async { result(value) }
    }
  }

  private static func copy(from source: URL, to target: URL) -> Bool {
    var failure: NSError?
    var copied = false
    NSFileCoordinator().coordinate(
      readingItemAt: source, options: [], writingItemAt: target, options: .forReplacing, error: &failure
    ) { from, to in
      let files = FileManager.default
      do {
        if files.fileExists(atPath: to.path) { try files.removeItem(at: to) }
        try files.copyItem(at: from, to: to)
        copied = true
      } catch {
        NSLog("Backup copy failed: \(error.localizedDescription)")
      }
    }
    return copied && failure == nil
  }

  private static func names(in folder: URL, prefix: String) -> [String] {
    let found = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    let names = found.map { file -> String in
      // iCloud Drive lists files that are not on the phone yet as ".name.icloud".
      guard file.hasPrefix("."), file.hasSuffix(".icloud") else { return file }
      return String(file.dropFirst().dropLast(".icloud".count))
    }
    return Array(Set(names.filter { $0.hasPrefix(prefix) && $0.hasSuffix(".zip") }))
  }

  private static func prune(_ folder: URL, prefix: String, keep: Int) {
    for name in names(in: folder, prefix: prefix).sorted(by: >).dropFirst(keep) {
      var failure: NSError?
      NSFileCoordinator().coordinate(
        writingItemAt: folder.appendingPathComponent(name), options: .forDeleting, error: &failure
      ) { url in
        try? FileManager.default.removeItem(at: url)
      }
    }
  }
}
