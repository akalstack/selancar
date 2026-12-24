import CSelancarBridge
import Foundation
import SelancarEngine

/// A file that Chromium brings. Chromium chooses its name in the folder, checks it, and marks it for macOS.
final class ChromiumDownload: PageDownload {
    let source: URL?
    weak var delegate: (any PageDownloadDelegate)?
    var isKeptByEngine: Bool { true }
    private let id: UInt64
    private let bridge: SelancarEngine

    init(_ download: SelancarDownload, bridge: SelancarEngine) {
        (id, source, self.bridge) = (download.id, URL(string: String(cString: download.url)), bridge)
    }

    func cancel() { bridge.download_cancel(id) }
    func pause() { bridge.download_pause(id) }
    func resume() { bridge.download_resume(id) }
    func keep() { bridge.download_keep(id) }
}

extension SelancarDownload {
    var isOver: Bool { state == SELANCAR_DOWNLOAD_DONE || state == SELANCAR_DOWNLOAD_CANCELLED }

    var news: PageDownloadNews {
        PageDownloadNews(
            file: URL(filePath: String(cString: path)), received: received, total: total < 0 ? nil : total, phase: phase)
    }

    private var phase: PageDownloadNews.Phase {
        switch state {
        case SELANCAR_DOWNLOAD_DONE: return .done
        case SELANCAR_DOWNLOAD_CANCELLED: return .cancelled
        case SELANCAR_DOWNLOAD_FAILED: return .failed(String(cString: problem), canResume: can_resume)
        default: break
        }
        switch danger {
        case SELANCAR_DOWNLOAD_SAFE: return state == SELANCAR_DOWNLOAD_PAUSED ? .paused : .running
        case SELANCAR_DOWNLOAD_INSECURE: return .held(.insecure)
        case SELANCAR_DOWNLOAD_HARMFUL: return .held(.harmful)
        // Also one that this version does not know.
        default: return .held(.unusual)
        }
    }
}
