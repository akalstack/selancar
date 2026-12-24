import AVFoundation
import SelancarCore
import SwiftUI

/// The person's own camera and microphone, before a site gets anything from them. It never starts by itself and never
/// asks macOS: without its yes there is no picture.
@Observable
final class DevicePreview {
    /// From 0 to 1.
    private(set) var level: CGFloat = 0
    private(set) var hasPicture = false
    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let work = DispatchQueue(label: "selancar.preview")
    @ObservationIgnored private var sound: AVCaptureAudioDataOutput?
    @ObservationIgnored private var listening: Task<Void, Never>?

    /// A pretend one of a test is no device of this Mac, so nothing is opened for it.
    func show(camera: String?, microphone: String?) {
        guard !AppFolders.usesScratch else { return }
        let inputs = [camera.map { ($0, AVMediaType.video) }, microphone.map { ($0, AVMediaType.audio) }].compactMap { $0 }
            .compactMap { Self.device($0, $1) }.compactMap { try? AVCaptureDeviceInput(device: $0) }
        guard !inputs.isEmpty else { return stop() }
        session.beginConfiguration()
        for input in session.inputs { session.removeInput(input) }
        for input in inputs where session.canAddInput(input) { session.addInput(input) }
        if sound == nil, microphone != nil {
            let output = AVCaptureAudioDataOutput()
            if session.canAddOutput(output) { session.addOutput(output) }
            sound = output
        }
        session.commitConfiguration()
        hasPicture = session.inputs.contains { $0.ports.contains { $0.mediaType == .video } }
        let session = Unchecked(session)
        work.async { if !session.value.isRunning { session.value.startRunning() } }
        listen()
    }

    /// Before the answer reaches the site: some cameras serve only one at a time.
    func stop() {
        listening?.cancel()
        listening = nil
        hasPicture = false
        level = 0
        let session = Unchecked(session)
        work.async { if session.value.isRunning { session.value.stopRunning() } }
    }

    static func access(_ kind: SitePermission) -> AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: kind == .camera ? .video : .audio)
    }

    private static func device(_ id: String, _ type: AVMediaType) -> AVCaptureDevice? {
        guard AVCaptureDevice.authorizationStatus(for: type) == .authorized else { return nil }
        // The engine calls the one of the system by a word of its own.
        return id == "default" ? .default(for: type) : AVCaptureDevice(uniqueID: id)
    }

    private func listen() {
        guard sound != nil, listening == nil else { return }
        listening = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                guard let self else { return }
                let power = sound?.connections.first?.audioChannels.first?.averagePowerLevel ?? -60
                level = min(max((CGFloat(power) + 50) / 50, 0), 1)
            }
        }
    }

    private struct Unchecked: @unchecked Sendable {
        let value: AVCaptureSession
        init(_ value: AVCaptureSession) { self.value = value }
    }
}

/// The picture as in a mirror, the way every camera shows people to themselves.
struct CameraPicture: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        if let connection = layer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
