import CoreGraphics
import Foundation

/// What plays in a page, as the engine knows it from the page's own media session.
public struct PageMedia: Equatable, Sendable {
    /// What the page lets somebody else do. Everything else has no button.
    public struct Abilities: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let play = Abilities(rawValue: 1)
        public static let previous = Abilities(rawValue: 2)
        public static let next = Abilities(rawValue: 4)
        public static let seek = Abilities(rawValue: 8)
        public static let step = Abilities(rawValue: 16)
        public static let float = Abilities(rawValue: 32)
        public static let microphone = Abilities(rawValue: 64)
        public static let camera = Abilities(rawValue: 128)
        public static let hangUp = Abilities(rawValue: 256)
    }

    /// Where it is, told once and then counted on. Something live has none.
    public struct Position: Equatable, Sendable {
        public var seconds: Double
        public var length: Double
        /// 1 is the usual speed, 0 stands still.
        public var rate: Double
        public var told: Date

        public init(seconds: Double, length: Double, rate: Double, told: Date) {
            (self.seconds, self.length, self.rate, self.told) = (seconds, length, rate, told)
        }

        public func seconds(at now: Date) -> Double {
            min(max(seconds + now.timeIntervalSince(told) * rate, 0), length)
        }
    }

    public var title: String
    public var artist: String
    public var isPlaying: Bool
    public var hasVideo: Bool
    public var isCall: Bool
    public var isFloating: Bool
    public var microphoneIsOn: Bool
    public var cameraIsOn: Bool
    public var abilities: Abilities
    public var position: Position?

    public init(
        title: String = "", artist: String = "", isPlaying: Bool = true, hasVideo: Bool = false, isCall: Bool = false,
        isFloating: Bool = false, microphoneIsOn: Bool = false, cameraIsOn: Bool = false, abilities: Abilities = .play,
        position: Position? = nil
    ) {
        (self.title, self.artist, self.isPlaying, self.hasVideo) = (title, artist, isPlaying, hasVideo)
        (self.isCall, self.isFloating, self.microphoneIsOn, self.cameraIsOn) = (isCall, isFloating, microphoneIsOn, cameraIsOn)
        (self.abilities, self.position) = (abilities, position)
    }
}

public enum PageMediaAction: Equatable, Sendable {
    case play, pause, stop, previous, next
    case step(by: Double)
    case seek(to: Double)
    case microphone, camera, hangUp
    /// Into a small window over everything.
    case float
    /// The same without being asked: only when the video is what the page is about, and not something beside its text.
    case floatByItself
    case land
}

/// An engine that can tell what plays. The player stays away from the others.
public protocol PageMediaSource: PageEngine {
    /// Nil when nothing plays, and nothing waits to go on.
    var media: PageMedia? { get }
    var mediaCover: CGImage? { get }
    func media(_ action: PageMediaAction)
    /// Pictures of the video of a page that is not shown, until it is nil again.
    func watchVideo(_ show: ((CGImage) -> Void)?)
}
