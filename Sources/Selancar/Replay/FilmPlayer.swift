import AppKit
import ImageIO
import SelancarCore

/// What a film shows besides its moments: one entry for each step, and the covered places of each picture.
struct FilmReel: Equatable {
    var frames: [ReplayFrame] = []
    var film = Film([])
    /// Of each picture, as parts of it.
    var covers: [String: [CGRect]] = [:]

    init() {}

    /// - Parameter showsCards: Without them neither a question nor its answer is anywhere in the film.
    init(_ frames: [ReplayFrame], showsCards: Bool = true) {
        self.frames = frames
        if !showsCards { for index in frames.indices { self.frames[index].cards = [] } }
        film = Film(self.frames.map(\.filmStep))
        for frame in frames {
            if let kept = frame.kept, let picture = kept.picture, let places = kept.covers { covers[picture] = places }
        }
    }
}

/// The pictures of a film: large ones around the moment in view, and a small one of each for dragging.
final class FilmPictures {
    struct Shot {
        var image: CGImage
        /// Of the picture as it is kept, also while a small one stands in for it.
        var size: CGSize
    }
    private let load: (String) async -> Data?
    private var full: [String: Shot] = [:]
    private(set) var small: [String: Shot] = [:]
    private var asked: Set<String> = []
    private var wanted: Set<String> = []
    /// One more is there.
    var changed: () -> Void = {}

    private static let smallWidth = 360

    init(load: @escaping (String) async -> Data?) { self.load = load }

    /// The same pictures, looked at in a second place.
    init(sharing other: FilmPictures) { (load, small) = (other.load, other.small) }

    /// The best that is there.
    func image(_ name: String) -> Shot? { full[name] ?? small[name] }

    /// All others are let go.
    func keepLarge(_ names: Set<String>) {
        wanted = names
        for name in full.keys where !names.contains(name) { full[name] = nil }
        for name in names where full[name] == nil && !asked.contains(name) {
            asked.insert(name)
            Task {
                let image = await decoded(name, widest: Picture.widest)
                asked.remove(name)
                guard let image, wanted.contains(name) else { return }
                full[name] = image
                changed()
            }
        }
    }

    /// For a video, which goes from one to the next and cannot show a small one instead.
    func large(_ name: String) async -> Shot? {
        if let image = full[name] { return image }
        return await decoded(name, widest: Picture.widest)
    }

    func loadSmall(_ names: [String]) async {
        for name in names where small[name] == nil {
            guard !Task.isCancelled else { return }
            let image = await decoded(name, widest: Self.smallWidth)
            // The chat may be deleted while one is read, and then nothing of it stays.
            guard !Task.isCancelled else { return }
            guard let image else { continue }
            small[name] = image
            changed()
        }
    }

    func removeAll() { (full, small, wanted) = ([:], [:], []) }

    private func decoded(_ name: String, widest: Int) async -> Shot? {
        guard let data = await load(name) else { return nil }
        return await Self.decode(data, widest)
    }

    /// Ready to be drawn, so nothing is left to do for the frame that shows it.
    @concurrent private static func decode(_ data: Data, _ widest: Int) async -> Shot? {
        let options =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
                // For the longer side. A tall page keeps its width.
                kCGImageSourceThumbnailMaxPixelSize: widest * 2,
            ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        else { return nil }
        let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = facts?[kCGImagePropertyPixelWidth] as? Int, height = facts?[kCGImagePropertyPixelHeight] as? Int
        return Shot(image: image, size: CGSize(width: width ?? image.width, height: height ?? image.height))
    }
}

/// Goes through a film. Whoever shows it moves it on, so it stands still where nobody sees it.
@Observable
final class FilmPlayer {
    private(set) var reel = FilmReel()
    private(set) var time = 0.0
    /// Of the step in view. It changes much less often than the time.
    private(set) var index = 0
    private(set) var isPlaying = false
    private(set) var speed = 1.0
    static let speeds = [1.0, 2, 4]
    @ObservationIgnored let pictures: FilmPictures
    /// Draws the moment. There is one place for each film.
    @ObservationIgnored var draw: () -> Void = {}
    /// The view of that place. A new one can come before the old one goes.
    @ObservationIgnored weak var viewer: AnyObject?

    init(pictures: FilmPictures) {
        self.pictures = pictures
        pictures.changed = { [weak self] in self?.draw() }
    }

    var film: Film { reel.film }
    var frame: ReplayFrame? { reel.frames.indices.contains(index) ? reel.frames[index] : nil }

    /// Stays at the same step, also when others came in before it.
    func show(_ next: FilmReel) {
        let old = frame?.id, place = film.scene(at: time).map { self.time - $0.start } ?? 0
        reel = next
        var time = min(time, film.length)
        if let old, let index = next.frames.firstIndex(where: { $0.id == old }), film.scenes.indices.contains(index) {
            let scene = film.scenes[index]
            time = scene.start + min(place, scene.length - 0.01)
        }
        move(to: time)
        if next.frames.isEmpty { pause() }
    }

    // MARK: Playing

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        guard !film.scenes.isEmpty, !isPlaying else { return }
        if time >= film.length { move(to: 0) }
        isPlaying = true
        draw()
    }

    func pause() { if isPlaying { isPlaying = false } }

    func set(speed: Double) { self.speed = speed }

    /// - Parameter seconds: Since the last frame. After a pause of the Mac it goes on where it was.
    func advance(by seconds: Double) {
        guard isPlaying else { return }
        move(to: time + min(seconds, 0.25) * speed)
        if time >= film.length { pause() }
    }

    // MARK: Going somewhere

    func seek(to time: Double) { move(to: time) }

    /// A step stands there with its target, and before the page changes.
    func go(to step: Int) {
        guard !film.scenes.isEmpty else { return }
        pause()
        move(to: film.rest(of: min(max(0, step), film.scenes.count - 1)))
    }

    private func move(to place: Double) {
        time = min(max(0, place), film.length)
        let step = film.scene(at: time)?.step ?? 0
        if step != index { index = step }
        let near = reel.frames.indices.clamped(to: max(0, step - 1)..<step + 3)
        pictures.keepLarge(Set(reel.frames[near].flatMap { $0.kept?.pictures ?? [] }))
        draw()
    }
}
