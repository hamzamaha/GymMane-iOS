import AppIntents
import Foundation

/// Filled in by the app. The widget extension also compiles this file so its
/// buttons can name the intent, but the system always performs it in the app.
enum WorkoutActions {
  static var handler: ((String) async -> Void)?
}

@available(iOS 17.0, *)
struct WorkoutActionIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "GymMane"
  static let isDiscoverable = false

  @Parameter(title: "Action")
  var action: String

  init() {}

  init(action: String) {
    self.action = action
  }

  func perform() async throws -> some IntentResult {
    await WorkoutActions.handler?(action)
    return .result()
  }
}
