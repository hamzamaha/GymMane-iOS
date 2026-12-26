import Foundation

/// Sideloading tools re-sign the app with a personal team and may rename the
/// App Group (AltStore appends the team id). Asking the system which group we
/// were really granted keeps the widgets working however the app was signed.
enum AppGroup {
  static let declared = "group.com.gymmane.app"

  static let id: String = {
    for candidate in [declared] + granted() where container(candidate) != nil {
      return candidate
    }
    return declared
  }()

  static var directory: URL? { container(id) }

  private static func container(_ group: String) -> URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
  }

  private static func granted() -> [String] {
    var groups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
    groups += profileGroups()
    let ours = groups.filter { $0.hasPrefix(declared) }
    return ours + groups.filter { !$0.hasPrefix(declared) }
  }

  private static func profileGroups() -> [String] {
    guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
          let data = try? Data(contentsOf: url),
          let start = data.range(of: Data("<?xml".utf8)),
          let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
          let plist = try? PropertyListSerialization.propertyList(
            from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil),
          let entitlements = (plist as? [String: Any])?["Entitlements"] as? [String: Any]
    else { return [] }
    return entitlements["com.apple.security.application-groups"] as? [String] ?? []
  }
}
