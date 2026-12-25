import AppKit
import SelancarCore
import SwiftUI
import UniformTypeIdentifiers

/// Before a video is saved: which sites are in it, a look through it, and which steps stay out.
struct FilmSaveSheet: View {
    let shell: ShellModel
    let model: ReplayModel
    @State private var video: FilmSaving
    @Environment(\.dismiss) private var dismiss

    init(shell: ShellModel, model: ReplayModel) {
        (self.shell, self.model) = (shell, model)
        _video = State(initialValue: FilmSaving(model))
    }

    var body: some View {
        SheetForm(title: say("Save as Video"), width: 620, height: 640) {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    FilmView(player: video.player).frame(height: 260)
                        .accessibilityElement().accessibilityLabel(video.player.frame?.kind.plainWords ?? "")
                    // The words below it in the video.
                    Text(video.player.frame?.kind.plainWords ?? "").words(12).foregroundStyle(Theme.quiet).lineLimit(1)
                    HStack(spacing: 4) {
                        FilmButtons(player: video.player) {
                            video.player.go(to: video.player.index + $0)
                        } toggle: {
                            video.player.togglePlay()
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.vertical, 8)
            } footer: {
                Text(say("Look through it before you give it to anybody. It is made on this Mac and sent nowhere."))
                    .modifier(SettingsFooter())
            }
            Section {
                Text(
                    video.sites.isEmpty
                        ? say("No site is in it.") : video.sites.formatted(.list(type: .and).locale(Language.current.locale))
                )
                .words(13).foregroundStyle(Theme.ink)
            } header: {
                Text(say("Sites in the video"))
            }
            if model.frames.contains(where: { !$0.cards.isEmpty }) {
                Section {
                    SwitchRow(
                        title: say("Questions and your answers"), detail: say("What Selancar asked you, and what you said."),
                        isOn: video.showsCards
                    ) { video.showsCards = $0 }
                }
                .disabled(video.progress != nil)
            }
            Section {
                ForEach(model.frames) { frame in
                    Toggle(
                        [frame.title, frame.site ?? ""].filter { !$0.isEmpty }.joined(separator: "  ·  "),
                        isOn: Binding {
                            !video.leftOut.contains(frame.id)
                        } set: {
                            if $0 { video.leftOut.remove(frame.id) } else { video.leftOut.insert(frame.id) }
                        }
                    )
                    .toggleStyle(.tick)
                }
            } header: {
                Text(say("Steps in the video"))
            }
            // It is made from what was chosen when it began.
            .disabled(video.progress != nil)
        } buttons: {
            if let problem = video.problem {
                Text(problem).words(12).foregroundStyle(Theme.warning).lineLimit(2)
            } else if let part = video.progress {
                ProgressView(value: part).frame(width: 160).accessibilityLabel(say("Making the video"))
            }
            Spacer()
            Button(say("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(say("Save…")) { save() }.buttonStyle(.main).keyboardShortcut(.defaultAction)
                .disabled(video.player.reel.frames.isEmpty || video.progress != nil)
        }
        .onDisappear { video.stop() }
        // The chat was deleted, and its pictures with it.
        .onChange(of: model.isGone) { _, isGone in if isGone { dismiss() } }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = say("Replay")
        guard panel.runModal() == .OK, let place = panel.url, let view = NSApp.keyWindow?.contentView else { return }
        video.save(to: place, colors: .init(in: view)) { dismiss() }
    }
}

/// What goes into a video, and how far it is.
@Observable
final class FilmSaving {
    let player: FilmPlayer
    @ObservationIgnored private let model: ReplayModel
    var leftOut: Set<String> = [] { didSet { refresh() } }
    /// Off, because what a person answered is theirs, and easily forgotten.
    var showsCards = false { didSet { refresh() } }
    private(set) var progress: Double?
    private(set) var problem: String?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(_ model: ReplayModel) {
        self.model = model
        player = FilmPlayer(pictures: FilmPictures(sharing: model.player.pictures))
        refresh()
    }

    var sites: [String] {
        player.reel.frames.compactMap(\.site).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private func refresh() {
        player.pause()
        player.show(FilmReel(Self.chosen(model.frames, without: leftOut), showsCards: showsCards))
    }

    /// The page after a step is where the next one happened. When that one stays out, so does its page.
    static func chosen(_ frames: [ReplayFrame], without leftOut: Set<String>) -> [ReplayFrame] {
        var all: [ReplayFrame] = [], isAfterGap = false
        for (index, frame) in frames.enumerated() {
            guard !leftOut.contains(frame.id) else {
                isAfterGap = true
                continue
            }
            var frame = frame
            if isAfterGap { frame.kept?.moved = nil }
            if frames.indices.contains(index + 1), leftOut.contains(frames[index + 1].id) { frame.kept?.after = nil }
            isAfterGap = false
            all.append(frame)
        }
        return all
    }

    func save(to place: URL, colors: FilmStage.Colors, then done: @escaping () -> Void) {
        guard progress == nil else { return }
        player.pause()
        (progress, problem) = (0, nil)
        let reel = player.reel, pictures = player.pictures
        work = Task {
            do {
                try await FilmVideo.write(reel, pictures, colors: colors, to: place) { self.progress = $0 }
                progress = nil
                done()
            } catch {
                progress = nil
                if !(error is CancellationError) { problem = say("The video could not be saved.") }
            }
        }
    }

    func stop() {
        work?.cancel()
        player.pause()
    }
}
