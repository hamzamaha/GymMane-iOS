import ActivityKit
import Flutter
import UIKit

enum LiveActivityBridge {
  private static let pendingKey = "gymmane.live.pending"
  private static var live: FlutterMethodChannel?
  private static var listening = false

  /// Called as early as possible: a button on the lock screen can launch the
  /// app in the background before Flutter is up.
  static func prepare() {
    WorkoutActions.handler = { await perform($0) }
  }

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "gymmane/live", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "takePending":
        listening = true
        result(UserDefaults.standard.dictionary(forKey: pendingKey))
        UserDefaults.standard.removeObject(forKey: pendingKey)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    live = channel

    FlutterMethodChannel(name: "gymmane/live_activity", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard #available(iOS 16.2, *) else {
          result(nil)
          return
        }
        switch call.method {
        case "update":
          guard let args = call.arguments as? [String: Any] else {
            result(FlutterError(code: "bad-args", message: "missing state", details: nil))
            return
          }
          Task { @MainActor in
            await LiveWorkoutActivity.update(args)
            result(nil)
          }
        case "end":
          Task { @MainActor in
            await LiveWorkoutActivity.end()
            result(nil)
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  @MainActor
  private static func perform(_ action: String) async {
    guard listening, let channel = live else {
      keep(action)
      return
    }
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
      channel.invokeMethod("action", arguments: action) { _ in done.resume() }
    }
    // Leaves Dart time to push the new state and move the rest notification
    // before iOS suspends the app again.
    try? await Task.sleep(nanoseconds: 700_000_000)
  }

  private static func keep(_ action: String) {
    guard #available(iOS 16.2, *),
          let state = Activity<WorkoutActivityAttributes>.activities.first?.content.state
    else { return }
    let defaults = UserDefaults.standard
    var pending = defaults.dictionary(forKey: pendingKey) ?? [:]
    let same = pending["index"] as? Int == state.index && pending["progress"] as? Int == state.progress
    let ids = same ? pending["ids"] as? [String] ?? [] : []
    pending = ["ids": ids + [action], "index": state.index, "progress": state.progress]
    defaults.set(pending, forKey: pendingKey)
  }
}

@available(iOS 16.2, *)
@MainActor
enum LiveWorkoutActivity {
  private static var current: Activity<WorkoutActivityAttributes>?

  static func update(_ args: [String: Any]) async {
    let restEnd = (args["restEnd"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
    let state = WorkoutActivityAttributes.ContentState(
      exercise: args["exercise"] as? String ?? "GymMane",
      detail: args["detail"] as? String ?? "",
      index: args["index"] as? Int ?? 0,
      total: args["total"] as? Int ?? 0,
      progress: args["progress"] as? Int ?? 0,
      restEnd: restEnd,
      restLabel: args["restLabel"] as? String ?? "",
      paused: args["paused"] as? Bool ?? false,
      actions: actions(args["actions"]),
      afterRest: actions(args["afterRest"])
    )
    // Going stale at the end of the rest makes iOS redraw the activity then,
    // even while the app is suspended.
    let content = ActivityContent(state: state, staleDate: restEnd)

    if current == nil {
      current = Activity<WorkoutActivityAttributes>.activities.first
    }
    if let activity = current, activity.activityState == .active || activity.activityState == .stale {
      await activity.update(content)
      return
    }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    do {
      current = try Activity.request(
        attributes: WorkoutActivityAttributes(startedAt: Date()),
        content: content,
        pushType: nil
      )
    } catch {
      NSLog("Live Activity request failed: \(error.localizedDescription)")
    }
  }

  static func end() async {
    for activity in Activity<WorkoutActivityAttributes>.activities {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
    current = nil
  }

  private static func actions(_ raw: Any?) -> [WorkoutLiveAction] {
    (raw as? [[String: Any]] ?? []).compactMap { item in
      guard let id = item["id"] as? String, let label = item["label"] as? String else { return nil }
      return WorkoutLiveAction(id: id, label: label)
    }
  }
}
