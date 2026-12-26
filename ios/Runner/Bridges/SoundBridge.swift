import AVFoundation
import Foundation

/// iOS plays notification sounds only from the bundle or Library/Sounds, only
/// as PCM-like audio and only up to 30 seconds. This turns the alarm sound the
/// user picked (mp3, m4a, wav...) into such a file.
enum NotificationSound {
  private static let prefix = "gymmane_rest_"
  private static let limit = 29.0

  static func prepare(_ path: String) -> String? {
    let files = FileManager.default
    let source = URL(fileURLWithPath: path)
    guard let library = files.urls(for: .libraryDirectory, in: .userDomainMask).first,
          let details = try? files.attributesOfItem(atPath: path)
    else { return nil }
    let folder = library.appendingPathComponent("Sounds", isDirectory: true)
    let stamp = Int((details[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
    let size = (details[.size] as? NSNumber)?.intValue ?? 0
    let name = "\(prefix)\(stamp)_\(size).caf"
    let target = folder.appendingPathComponent(name)
    if files.fileExists(atPath: target.path) { return name }
    do {
      try files.createDirectory(at: folder, withIntermediateDirectories: true)
      for old in try files.contentsOfDirectory(atPath: folder.path) where old.hasPrefix(prefix) {
        try? files.removeItem(at: folder.appendingPathComponent(old))
      }
      try convert(source, to: target)
      return name
    } catch {
      try? files.removeItem(at: target)
      NSLog("Alarm sound conversion failed: \(error.localizedDescription)")
      return nil
    }
  }

  private static func convert(_ source: URL, to target: URL) throws {
    let input = try AVAudioFile(forReading: source)
    let format = input.processingFormat
    let output = try AVAudioFile(forWriting: target, settings: [
      AVFormatIDKey: kAudioFormatLinearPCM,
      AVSampleRateKey: format.sampleRate,
      AVNumberOfChannelsKey: format.channelCount,
      AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false,
      AVLinearPCMIsBigEndianKey: false,
    ])
    var left = min(input.length, AVAudioFramePosition(limit * format.sampleRate))
    while left > 0 {
      let chunk = AVAudioFrameCount(min(left, 32_768))
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return }
      try input.read(into: buffer, frameCount: chunk)
      if buffer.frameLength == 0 { return }
      try output.write(from: buffer)
      left -= AVAudioFramePosition(buffer.frameLength)
    }
  }
}
