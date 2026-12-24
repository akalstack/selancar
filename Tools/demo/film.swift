// Makes the made-up song and film of the media pages, with the codecs of macOS:
//   swift Tools/demo/film.swift Tools/demo/media
// A dot that swims over a wave, and two quiet tones. H.264 and AAC, as one file and in pieces for a stream.
import AVFoundation
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

let folder = URL(filePath: CommandLine.arguments[1])
let seconds = 24, fps: Int32 = 12, size = CGSize(width: 480, height: 270), rate = 44_100.0

func frame(_ index: Int, _ pool: CVPixelBufferPool) -> CVPixelBuffer {
    var made: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
    let buffer = made!
    CVPixelBufferLockBaseAddress(buffer, [])
    let context = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    context.setFillColor(CGColor(red: 0.98, green: 0.72, blue: 0.45, alpha: 1))
    context.fill(CGRect(origin: .zero, size: size))
    context.setFillColor(CGColor(red: 0.10, green: 0.42, blue: 0.58, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: size.width, height: 110))
    let time = Double(index) / Double(fps)
    context.setFillColor(CGColor(red: 1, green: 0.95, blue: 0.85, alpha: 1))
    context.fillEllipse(in: CGRect(x: 30 + time / Double(seconds) * 380, y: 95 + sin(time * 2) * 20, width: 44, height: 44))
    CVPixelBufferUnlockBaseAddress(buffer, [])
    return buffer
}

func sound(from start: Int, count: Int) -> CMSampleBuffer {
    var samples = [Int16](repeating: 0, count: count * 2)
    for i in 0..<count {
        let time = Double(start + i) / rate, tone = time.truncatingRemainder(dividingBy: 2) < 1 ? 330.0 : 440
        let value = Int16(sin(2 * .pi * tone * time) * 2400)
        (samples[i * 2], samples[i * 2 + 1]) = (value, value)
    }
    var description = AudioStreamBasicDescription(
        mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, mBytesPerPacket: 4, mFramesPerPacket: 1,
        mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
    var format: CMAudioFormatDescription?, block: CMBlockBuffer?, result: CMSampleBuffer?
    CMAudioFormatDescriptionCreate(
        allocator: nil, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
        formatDescriptionOut: &format)
    let bytes = samples.count * 2
    CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
        dataLength: bytes, flags: 0, blockBufferOut: &block)
    CMBlockBufferReplaceDataBytes(with: samples, blockBuffer: block!, offsetIntoDestination: 0, dataLength: bytes)
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: block!, formatDescription: format!, sampleCount: count,
        presentationTimeStamp: CMTime(value: CMTimeValue(start), timescale: CMTimeScale(rate)), packetDescriptions: nil,
        sampleBufferOut: &result)
    return result!
}

final class Pieces: NSObject, AVAssetWriterDelegate {
    var names: [(String, Double)] = []
    func assetWriter(
        _ writer: AVAssetWriter, didOutputSegmentData data: Data, segmentType: AVAssetSegmentType,
        segmentReport: AVAssetSegmentReport?
    ) {
        if segmentType == .initialization { return try! data.write(to: folder.appending(path: "film-start.mp4")) }
        let name = "film-\(names.count + 1).m4s"
        try! data.write(to: folder.appending(path: name))
        names.append((name, segmentReport?.trackReports.first?.duration.seconds ?? 0))
    }
}

func write(_ writer: AVAssetWriter) async {
    let video = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 60_000, AVVideoMaxKeyFrameIntervalKey: 24],
        ])
    let audio = AVAssetWriterInput(
        mediaType: .audio,
        outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 64_000,
        ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: video,
        sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.width,
            kCVPixelBufferHeightKey as String: size.height,
        ])
    // Else each of the two waits for the other.
    (video.expectsMediaDataInRealTime, audio.expectsMediaDataInRealTime) = (true, true)
    writer.add(video)
    writer.add(audio)
    precondition(writer.startWriting(), "\(writer.error!)")
    writer.startSession(atSourceTime: .zero)
    let step = Int(rate) / Int(fps)
    for index in 0..<seconds * Int(fps) {
        while !video.isReadyForMoreMediaData || !audio.isReadyForMoreMediaData { try! await Task.sleep(for: .milliseconds(2)) }
        adaptor.append(
            frame(index, adaptor.pixelBufferPool!), withPresentationTime: CMTime(value: CMTimeValue(index), timescale: fps))
        audio.append(sound(from: index * step, count: step))
    }
    video.markAsFinished()
    audio.markAsFinished()
    await writer.finishWriting()
    precondition(writer.status == .completed, "\(String(describing: writer.error))")
}

try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let film = folder.appending(path: "film.mp4")
try? FileManager.default.removeItem(at: film)
let whole = try AVAssetWriter(outputURL: film, fileType: .mp4)
whole.shouldOptimizeForNetworkUse = true
await write(whole)

let pieces = Pieces(), stream = AVAssetWriter(contentType: .mpeg4Movie)
stream.outputFileTypeProfile = .mpeg4AppleHLS
stream.preferredOutputSegmentInterval = CMTime(value: 4, timescale: 1)
stream.initialSegmentStartTime = .zero
stream.delegate = pieces
await write(stream)
let list =
    ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-TARGETDURATION:5", "#EXT-X-MAP:URI=\"film-start.mp4\""]
    + pieces.names.flatMap { ["#EXTINF:\($0.1),", $0.0] } + ["#EXT-X-ENDLIST", ""]
try list.joined(separator: "\n").write(to: folder.appending(path: "film.m3u8"), atomically: true, encoding: .utf8)
