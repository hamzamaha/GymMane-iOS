import Accelerate
import AVFoundation
import Flutter
import Photos

enum VideoBridge {
  private static let worker = DispatchQueue(label: "gymmane.video", qos: .userInitiated)
  private static var writer: Mp4Writer?

  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "gymmane/video", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        let args = call.arguments as? [String: Any] ?? [:]
        func reply(_ job: @escaping () throws -> Any?) {
          worker.async {
            do {
              let value = try job()
              DispatchQueue.main.async { result(value) }
            } catch {
              DispatchQueue.main.async {
                result(FlutterError(code: "video", message: error.localizedDescription, details: nil))
              }
            }
          }
        }
        switch call.method {
        case "start":
          guard let path = args["path"] as? String else {
            result(FlutterError(code: "video", message: "path", details: nil))
            return
          }
          let width = args["width"] as? Int ?? 1080
          let height = args["height"] as? Int ?? 1920
          let fps = args["fps"] as? Int ?? 30
          reply {
            writer?.cancel()
            writer = try Mp4Writer(path: path, width: width, height: height, fps: fps)
            return true
          }
        case "frame":
          guard let rgba = args["rgba"] as? FlutterStandardTypedData else {
            result(FlutterError(code: "video", message: "rgba", details: nil))
            return
          }
          let stride = args["stride"] as? Int ?? 0
          reply {
            guard let writer = writer else { throw VideoError("not started") }
            try writer.frame(rgba.data, stride: stride)
            return true
          }
        case "finish":
          reply {
            guard let open = writer else { throw VideoError("not started") }
            writer = nil
            return try open.finish()
          }
        case "cancel":
          reply {
            writer?.cancel()
            writer = nil
            return true
          }
        case "save":
          guard let path = args["path"] as? String else {
            result(FlutterError(code: "video", message: "path", details: nil))
            return
          }
          save(URL(fileURLWithPath: path), result)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }

  private static func save(_ file: URL, _ result: @escaping FlutterResult) {
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else {
        DispatchQueue.main.async { result(false) }
        return
      }
      PHPhotoLibrary.shared().performChanges({
        PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: file, options: nil)
      }, completionHandler: { saved, _ in
        DispatchQueue.main.async { result(saved) }
      })
    }
  }
}

private struct VideoError: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

private final class Mp4Writer {
  private let url: URL
  private let width: Int
  private let height: Int
  private let fps: Int
  private let writer: AVAssetWriter
  private let input: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  private var count: Int64 = 0

  init(path: String, width: Int, height: Int, fps: Int) throws {
    url = URL(fileURLWithPath: path)
    self.width = width
    self.height = height
    self.fps = fps
    try? FileManager.default.removeItem(at: url)
    writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
      AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 10_000_000,
        AVVideoMaxKeyFrameIntervalKey: fps,
      ],
    ])
    input.expectsMediaDataInRealTime = false
    adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: width,
      kCVPixelBufferHeightKey as String: height,
    ])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? VideoError("start") }
    writer.startSession(atSourceTime: .zero)
  }

  func frame(_ rgba: Data, stride: Int) throws {
    let sourceRow = (stride > 0 ? stride : width) * 4
    guard sourceRow >= width * 4, rgba.count >= sourceRow * height else { throw VideoError("frame size") }
    while !input.isReadyForMoreMediaData {
      guard writer.status == .writing else { throw writer.error ?? VideoError("writer") }
      Thread.sleep(forTimeInterval: 0.005)
    }
    guard let pool = adaptor.pixelBufferPool else { throw VideoError("no pool") }
    var made: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
    guard let buffer = made else { throw VideoError("no buffer") }
    CVPixelBufferLockBaseAddress(buffer, [])
    let failed = rgba.withUnsafeBytes { raw -> Bool in
      guard let from = raw.baseAddress, let to = CVPixelBufferGetBaseAddress(buffer) else { return true }
      var source = vImage_Buffer(
        data: UnsafeMutableRawPointer(mutating: from),
        height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: sourceRow)
      var target = vImage_Buffer(
        data: to,
        height: vImagePixelCount(height), width: vImagePixelCount(width),
        rowBytes: CVPixelBufferGetBytesPerRow(buffer))
      let bgra: [UInt8] = [2, 1, 0, 3]
      return vImagePermuteChannels_ARGB8888(&source, &target, bgra, vImage_Flags(kvImageNoFlags)) != kvImageNoError
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    if failed { throw VideoError("convert") }
    let time = CMTime(value: count, timescale: CMTimeScale(fps))
    guard adaptor.append(buffer, withPresentationTime: time) else { throw writer.error ?? VideoError("append") }
    count += 1
  }

  func finish() throws -> String {
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: count, timescale: CMTimeScale(fps)))
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else { throw writer.error ?? VideoError("finish") }
    return url.path
  }

  func cancel() {
    if writer.status == .writing { writer.cancelWriting() }
    try? FileManager.default.removeItem(at: url)
  }
}
