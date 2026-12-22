// Records one window and the time each new frame reached the screen.
// Usage: FrameMeter <pid> <seconds> <video.mp4> <frames.json>
// Needs the Screen Recording permission. Stops early when the app quits.
import AVFoundation
import CoreGraphics
import ScreenCaptureKit

final class Recorder: NSObject, SCStreamOutput, @unchecked Sendable {
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    // Only used on the capture queue until the stream has stopped.
    private(set) var times: [Double] = []
    private(set) var skipped = 0

    init(url: URL, width: Int, height: Int) throws {
        writer = try AVAssetWriter(url: url, fileType: .mp4)
        input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000],
            ])
        input.expectsMediaDataInRealTime = true
        writer.add(input)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard
            let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?
                .first,
            let status = info[.status] as? Int, status == SCFrameStatus.complete.rawValue,
            let ticks = info[.displayTime] as? UInt64
        else { return }
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        times.append(Double(ticks) * Double(base.numer) / Double(base.denom) / 1e9)
        if writer.status == .unknown {
            writer.startWriting()
            writer.startSession(atSourceTime: buffer.presentationTimeStamp)
        }
        if input.isReadyForMoreMediaData { input.append(buffer) } else { skipped += 1 }
    }
}

// Connects this command line tool to the window server.
_ = CGMainDisplayID()
let arguments = CommandLine.arguments
guard arguments.count == 5, let pid = Int32(arguments[1]), let seconds = Double(arguments[2]) else {
    print("Usage: FrameMeter <pid> <seconds> <video.mp4> <frames.json>")
    exit(2)
}
func findWindow() async throws -> (SCWindow, SCDisplay)? {
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    let window = content.windows
        .filter { $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.frame.width > 300 }
        .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    guard let window, let display = content.displays.first(where: { $0.frame.contains(window.frame.origin) }) else { return nil }
    return (window, display)
}
var found = try await findWindow()
for _ in 0..<50 where found == nil {
    try await Task.sleep(for: .milliseconds(100))
    found = try await findWindow()
}
guard let (window, display) = found else {
    print("No window found for process \(pid)")
    exit(1)
}
// The place on screen and not the window itself: a window capture shrinks when macOS attaches a helper window.
let filter = SCContentFilter(display: display, including: [window])
let configuration = SCStreamConfiguration()
let scale = CGFloat(filter.pointPixelScale)
configuration.width = Int(window.frame.width * scale) / 2 * 2
configuration.height = Int(window.frame.height * scale) / 2 * 2
configuration.sourceRect = window.frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
configuration.minimumFrameInterval = .zero
configuration.queueDepth = 8
configuration.showsCursor = true
configuration.ignoreShadowsSingleWindow = true

let video = URL(fileURLWithPath: arguments[3])
try? FileManager.default.removeItem(at: video)
let recorder = try Recorder(url: video, width: configuration.width, height: configuration.height)
let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
try stream.addStreamOutput(recorder, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames", qos: .userInteractive))
try await stream.startCapture()
print("Recording")
let end = Date.now.addingTimeInterval(seconds)
while Date.now < end, kill(pid, 0) == 0 { try await Task.sleep(for: .milliseconds(200)) }
try? await stream.stopCapture() as Void
recorder.input.markAsFinished()
await recorder.writer.finishWriting()
let result: [String: Any] = ["frames": recorder.times, "notWritten": recorder.skipped]
try JSONSerialization.data(withJSONObject: result).write(to: URL(fileURLWithPath: arguments[4]))
print("Saved \(recorder.times.count) frames")
