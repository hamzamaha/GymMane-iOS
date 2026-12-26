import ActivityKit
import Foundation

struct WorkoutLiveAction: Codable, Hashable, Identifiable {
  var id: String
  var label: String
}

@available(iOS 16.2, *)
struct WorkoutActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var exercise: String
    var detail: String
    var index: Int
    var total: Int
    var progress: Int
    var restEnd: Date?
    var restLabel: String
    var paused: Bool
    var actions: [WorkoutLiveAction]
    var afterRest: [WorkoutLiveAction]
  }

  var startedAt: Date
}
