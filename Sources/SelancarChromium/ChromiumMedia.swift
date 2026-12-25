import CoreGraphics
import Foundation
import CSelancarBridge
import SelancarEngine

extension ChromiumPage: @MainActor PageMediaSource {
    func mediaChanged(_ new: SelancarMediaState) {
        media = new.is_there ? PageMedia(new, told: Date()) : nil
        if media == nil { watching = nil }
        delegate?.pageMediaDidChange(self)
    }

    func mediaPicture(_ picture: CGImage?, isVideo: Bool) {
        if isVideo {
            if let picture { watching?(picture) }
        } else {
            mediaCover = picture
            delegate?.pageMediaDidChange(self)
        }
    }

    func watchVideo(_ show: ((CGImage) -> Void)?) {
        let was = watching != nil
        watching = show
        if was != (show != nil) { bridge.page_media_watch(id, show != nil) }
    }

    func media(_ action: PageMediaAction) {
        let (kind, value): (SelancarMediaAction, Double) =
            switch action {
            case .play: (SELANCAR_MEDIA_PLAY, 0)
            case .pause: (SELANCAR_MEDIA_PAUSE, 0)
            case .stop: (SELANCAR_MEDIA_STOP, 0)
            case .previous: (SELANCAR_MEDIA_PREVIOUS, 0)
            case .next: (SELANCAR_MEDIA_NEXT, 0)
            case .step(let seconds): (SELANCAR_MEDIA_SEEK_BY, seconds)
            case .seek(let seconds): (SELANCAR_MEDIA_SEEK_TO, seconds)
            case .microphone: (SELANCAR_MEDIA_MICROPHONE, 0)
            case .camera: (SELANCAR_MEDIA_CAMERA, 0)
            case .hangUp: (SELANCAR_MEDIA_HANG_UP, 0)
            case .float: (SELANCAR_MEDIA_FLOAT, 1)
            case .floatByItself: (SELANCAR_MEDIA_FLOAT, 2)
            case .land: (SELANCAR_MEDIA_FLOAT, 0)
            }
        bridge.page_media(id, kind, value)
    }
}

extension PageMedia {
    init(_ state: SelancarMediaState, told: Date) {
        let known: [(Bool, Abilities)] = [
            (state.can_play, .play), (state.can_go_back, .previous), (state.can_go_on, .next), (state.can_seek, .seek),
            (state.can_seek_by, .step), (state.can_float, .float), (state.has_microphone, .microphone),
            (state.has_camera, .camera), (state.can_hang_up, .hangUp),
        ]
        self.init(
            title: state.title.map { String(cString: $0) } ?? "", artist: state.artist.map { String(cString: $0) } ?? "",
            isPlaying: state.is_playing, hasVideo: state.has_video, isCall: state.is_call, isFloating: state.is_floating,
            microphoneIsOn: state.microphone_is_on, cameraIsOn: state.camera_is_on,
            abilities: Abilities(known.filter(\.0).map(\.1)),
            position: state.duration > 0
                ? Position(seconds: state.position, length: state.duration, rate: state.rate, told: told) : nil)
    }
}
