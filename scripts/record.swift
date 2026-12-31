// Records only the demo app's windows, so nothing else on the screen can end up in the video.
// swiftc scripts/record.swift -o .build/tools/record; .build/tools/record <file.mov> <seconds> <width> <height>
import AVFoundation
import ScreenCaptureKit

final class Watcher: NSObject, SCRecordingOutputDelegate, SCStreamDelegate, @unchecked Sendable {
    let done = DispatchSemaphore(value: 0)
    func recordingOutputDidFinishRecording(_ output: SCRecordingOutput) { done.signal() }
    func recordingOutput(_ output: SCRecordingOutput, didFailWithError error: Error) { print("failed:", error); done.signal() }
}

let args = CommandLine.arguments
let (width, height) = (Double(args[3])!, Double(args[4])!)
let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
guard let app = content.applications.first(where: { $0.bundleIdentifier == "io.github.arjinjoshi.CopyAttic.demo" }),
      let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { print("the demo is not running"); exit(1) }
let settings = SCStreamConfiguration()
settings.sourceRect = CGRect(x: (Double(display.width) - width) / 2, y: (Double(display.height) - height) / 2, width: width, height: height).integral
(settings.width, settings.height) = (Int(width) * 2, Int(height) * 2)
settings.minimumFrameInterval = CMTime(value: 1, timescale: 60)
settings.showsCursor = false
settings.capturesAudio = false
settings.colorSpaceName = CGColorSpace.sRGB
let watcher = Watcher()
let stream = SCStream(filter: SCContentFilter(display: display, including: [app], exceptingWindows: []), configuration: settings, delegate: watcher)
let output = SCRecordingOutputConfiguration()
output.outputURL = URL(filePath: args[1])
output.videoCodecType = .hevc
output.outputFileType = .mov
let recording = SCRecordingOutput(configuration: output, delegate: watcher)
try stream.addRecordingOutput(recording)
try await stream.startCapture()
try await Task.sleep(for: .seconds(Double(args[2])!))
try await stream.stopCapture()
_ = await Task.detached { watcher.done.wait(timeout: .now() + 5) }.value
print("recorded", args[1])
