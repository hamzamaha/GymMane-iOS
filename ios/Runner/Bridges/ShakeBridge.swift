import CoreMotion
import Flutter

enum ShakeBridge {
  private static let motion = CMMotionManager()
  private static var peaks = 0
  private static var firstPeak = 0.0
  private static var lastPeak = 0.0
  private static var lastShake = 0.0
  private static var push = 0.0

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "gymmane/shake", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "start":
        result(start(channel))
      case "stop":
        motion.stopAccelerometerUpdates()
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func start(_ channel: FlutterMethodChannel) -> Bool {
    guard motion.isAccelerometerAvailable else { return false }
    if motion.isAccelerometerActive { return true }
    motion.accelerometerUpdateInterval = 0.02
    motion.startAccelerometerUpdates(to: .main) { data, _ in
      guard let data = data else { return }
      let a = data.acceleration
      let force = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
      let now = data.timestamp
      if force < 2.2 || now - lastPeak < 0.09 { return }
      if now - firstPeak > 0.9 {
        peaks = 0
        firstPeak = now
        push = 0
      }
      peaks += 1
      lastPeak = now
      if abs(a.x) > abs(push) { push = a.x }
      if peaks >= 2 && now - lastShake > 1.2 {
        lastShake = now
        peaks = 0
        // Core Motion's axes point the opposite way to Android's sensor.
        channel.invokeMethod("shake", arguments: push < 0 ? -1 : 1)
      }
    }
    return true
  }
}
