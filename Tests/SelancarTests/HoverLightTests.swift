import AppKit
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

extension AppTests {
    /// What lights up below a pointer that comes the way of the real one.
    @Suite struct HoverLightTests: MotionRoom {
        let shell: ShellModel
        let window: BrowserWindow

        init() {
            Preferences.useScratch()
            (shell, window) = testWindow(ai: .temporary(api: PretendAI.shared.api))
            shell.ai.set(.all)
            window.pretendsToBeActive = true
        }

        /// The middle of each feature below the input. The open list lies on the first ones, and the others can be seen beside it.
        private var features: [CGPoint] {
            let input = layout.input(height: shell.inputHeight), gap = StartFeatureLabel.gap
            let widths = shell.startFeatures.map {
                NSHostingView(rootView: StartFeatureLabel(feature: $0).fixedSize().environment(shell.motion)).fittingSize.width
            }
            var x = input.midX - (widths.reduce(0, +) + gap * CGFloat(widths.count - 1)) / 2
            return widths.map { width in
                defer { x += width + gap }
                return CGPoint(x: x + width / 2, y: input.maxY + 60)
            }
        }

        /// What is brighter or darker than without a pointer, and is not the text cursor.
        private func lights(from dark: Film) throws -> [CGRect] {
            try differences(from: dark, above: 0.005).filter { $0.width > 8 }
        }

        @Test func `the features behind an open list stay dark`() async throws {
            try await until("every feature") { shell.startFeatures == StartFeature.allCases }
            window.makeFirstResponder(nil)
            await window.rest()
            let pointer = RealPointer(in: window), without = try #require(Film.now(of: window))
            await pointer.move(to: features[0])
            await window.rest()
            #expect(try !lights(from: without).isEmpty, "a feature lights up")
            shell.togglePicker(.providers)
            await window.rest()
            window.makeFirstResponder(nil)
            let list = PickerView.frame(in: layout, shell: shell)
            try #require(list.contains(features[0]) && features.last.map(list.contains) == false)
            await pointer.move(to: nil)
            await window.rest()
            let dark = try #require(Film.now(of: window))
            // From a feature that can still be seen onto the list.
            for place in features.reversed() {
                await pointer.move(to: place)
                await window.rest(quiet: .milliseconds(60))
                // The light of the one before needs a moment to go, on a slow Mac a longer one.
                func seen() -> [CGRect] { (try? lights(from: dark)) ?? [] }
                if list.contains(place) {
                    try await until("no light beside the list at \(place), \(list)", sees: seen) {
                        seen().allSatisfy { list.insetBy(dx: -9, dy: -9).contains($0) }
                    }
                } else {
                    try await until("beside the list it can still be clicked: \(place)") { !seen().isEmpty }
                }
            }
        }

        /// The owner on 2026-12-25: "clicking it should not need an animation", only for the picture of Tasks.
        @Test func `a click on Tasks ends the movement of its picture, until the pointer really left`() async throws {
            shell.motion.override(.full)
            try await until("every feature") { shell.startFeatures == StartFeature.allCases }
            window.makeFirstResponder(nil)
            await window.rest()
            var place = CGPoint(x: 500, y: 300)
            shell.pointerPlace = { place }
            /// Its row can be another one beside the list.
            func isPlaying(_ feature: StartFeature) -> Bool {
                all(FeaturePictureView.self).contains { $0.feature == feature && $0.isPlaying }
            }
            func click(_ point: CGPoint) throws {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    let event = NSEvent.mouseEvent(
                        with: type, location: CGPoint(x: point.x, y: window.contentView!.bounds.height - point.y),
                        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                    window.sendEvent(try #require(event))
                }
            }
            let pointer = RealPointer(in: window)
            let tasks = features[try #require(shell.startFeatures.firstIndex(of: .tasks))]
            await pointer.move(to: tasks)
            try await until("the tick below the pointer") { isPlaying(.tasks) }
            try click(tasks)
            try await until("the list") { shell.isListOpen }
            try await until("a still picture") { !isPlaying(.tasks) }

            // The row goes aside and comes back, and the hand rests.
            await window.rest()
            #expect(!isPlaying(.tasks))
            shell.closeList(from: .pointer)
            await pointer.move(to: nil)
            await pointer.move(to: tasks)
            #expect(!isPlaying(.tasks), "the pointer did not leave, only the row did")
            await window.rest()
            #expect(!isPlaying(.tasks))

            place.x += 200
            await pointer.move(to: nil)
            place.x -= 200
            await pointer.move(to: tasks)
            try await until("the tick after the pointer came back") { isPlaying(.tasks) }
        }

        @Test func `a list that opens over a pointer that rests takes the light from what it covers`() async throws {
            try await until("every feature") { shell.startFeatures == StartFeature.allCases }
            window.makeFirstResponder(nil)
            await window.rest()
            let pointer = RealPointer(in: window)
            shell.togglePicker(.providers)
            await window.rest()
            window.makeFirstResponder(nil)
            let list = PickerView.frame(in: layout, shell: shell), dark = try #require(Film.now(of: window))
            shell.togglePicker(.providers)
            await pointer.move(to: features[0])
            await window.rest()
            shell.togglePicker(.providers)
            await window.rest()
            window.makeFirstResponder(nil)
            await window.rest()
            let lights = try lights(from: dark)
            #expect(lights.allSatisfy { list.insetBy(dx: -9, dy: -9).contains($0) }, "\(lights), list \(list)")
            // It closes, and nobody moved.
            shell.togglePicker(.providers)
            await window.rest()
            #expect(try !self.lights(from: dark).isEmpty)
        }

        // MARK: One place decides

        struct Lamp: View {
            @Observable final class Seen { var isOver = false }
            let seen: Seen
            var body: some View {
                Button {
                } label: {
                    Color.gray.frame(width: 100, height: 100)
                }.buttonStyle(.plain)
                    .onHover { seen.isOver = $0 }
            }
        }

        @Test func `a button lights up when what covered it goes, also when nobody moves`() async throws {
            let seen = Lamp.Seen(), host = HostView<AnyView>.of(Lamp(seen: seen), shell.motion, nil),
                cover = SurfaceView(fill: Theme.warning)
            host.frame = CGRect(x: 400, y: 300, width: 100, height: 100)
            cover.frame = host.frame
            let content = try #require(window.contentView)
            content.addSubview(host)
            content.addSubview(cover)
            await window.rest()
            let place = host.convert(host.bounds, to: nil), pointer = RealPointer(in: window)
            await pointer.move(to: CGPoint(x: place.midX, y: content.bounds.height - place.midY))
            await window.rest()
            #expect(!seen.isOver, "it is covered")
            cover.removeFromSuperview()
            try await until("the light after the cover went") { seen.isOver }
            content.addSubview(cover)
            try await until("dark below the cover") { !seen.isOver }
            cover.isHidden = true
            try await until("the light after the cover was hidden") { seen.isOver }
            host.isHidden = true
            try await until("dark while it is hidden") { !seen.isOver }
            host.isHidden = false
            try await until("the light when it is there again") { seen.isOver }
            host.setFrameOrigin(CGPoint(x: 700, y: 300))
            try await until("dark when it moved away") { !seen.isOver }
            host.setFrameOrigin(CGPoint(x: 400, y: 300))
            try await until("the light when it moved below the pointer") { seen.isOver }
            let sheet = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: .titled, backing: .buffered, defer: false)
            sheet.isReleasedWhenClosed = false
            window.beginSheet(sheet) { _ in }
            try await until("dark behind a sheet") { !seen.isOver }
            window.endSheet(sheet)
            try await until("the light when the sheet is gone") { seen.isOver }
        }

        @Test func `Settings that open below a pointer light up what it is on`() async throws {
            _ = await page("bay")
            window.makeFirstResponder(nil)
            let row = CGPoint(x: layout.card.minX + 80, y: layout.card.minY + 180), pointer = RealPointer(in: window)
            await pointer.move(to: row)
            shell.openSettings()
            await window.rest()
            window.makeFirstResponder(nil)
            await window.rest()
            let lit = try #require(Film.now(of: window))
            await pointer.move(to: nil)
            await window.rest()
            let lights = try lights(from: lit)
            #expect(lights.contains { $0.insetBy(dx: -9, dy: -9).contains(row) }, "\(lights)")
        }

        /// The surface that takes a click there.
        private func top(at point: CGPoint) -> HostView<AnyView>? {
            let content = window.contentView!
            var view = content.hitTest(
                content.superview!.convert(CGPoint(x: point.x, y: content.bounds.height - point.y), from: nil))
            while let next = view, !(next is HostView<AnyView>) { view = next.superview }
            return view as? HostView<AnyView>
        }

        @Test func `whatever lies on something else keeps it dark`() async throws {
            _ = await page("bay")
            await pageAndChat()
            let hosts = all(HostView<AnyView>.self), pointer = RealPointer(in: window)
            func look(_ what: String) async {
                await window.rest()
                for y in stride(from: 20.0, to: 800, by: 52) {
                    for x in stride(from: 16.0, to: 1200, by: 74) {
                        let point = CGPoint(x: x, y: y)
                        await pointer.move(to: point)
                        PointerLook.look()
                        let lit = hosts.filter(\.isLit).map(\.name), top = [top(at: point)?.name].compactMap(\.self)
                        #expect(lit == top, "\(what), \(point)")
                        for spot in all(SpotView.self) where spot.isLit {
                            #expect(spot.isOnTop(at: window.mouseLocationOutsideOfEventStream), "\(what): \(spot.label.text)")
                        }
                    }
                }
            }
            await look("a page and a chat")
            shell.notify(Notice(text: "Something was done.", kind: "test"))
            await look("a notice")
            for (name, move) in [
                ("the command window", Move.commands), ("the address", .address), ("find", .find), ("the site panel", .site),
                ("the list of tasks", .list), ("the whole chat", .fullChat),
            ] {
                move.there(shell, [])
                await look(name)
                move.back(shell)
                await window.rest()
            }
            for kind in [PickerModel.Kind.providers, .permission, .add, .connectors, .skills, .tabs] {
                shell.togglePicker(kind)
                await look("\(kind) over a chat")
                shell.togglePicker(kind)
            }
            shell.store.openNewTab(from: .keyboard)
            for kind in [PickerModel.Kind.providers, .permission, .add, .connectors, .skills, .tabs] {
                shell.togglePicker(kind)
                await look("\(kind) over a new tab")
                shell.togglePicker(kind)
            }
        }

        // MARK: The shape of the pointer

        private func shape(at point: CGPoint, _ pointer: RealPointer) async -> NSCursor {
            NSCursor.crosshair.set()
            await pointer.move(to: point)
            PointerLook.look()
            return NSCursor.current
        }

        @Test func `the text cursor is only where a click goes into the text`() async throws {
            let tab = await page("bay")
            shell.store.openNewTab(from: .keyboard)
            shell.input?.sharedTabs = [tab]
            await window.rest()
            let input = window.stage.input.frame, pointer = RealPointer(in: window)
            func at(_ x: CGFloat, _ y: CGFloat) async -> NSCursor {
                await shape(at: CGPoint(x: input.minX + x, y: input.minY + y), pointer)
            }
            for x in stride(from: 12.0, to: input.width - 8, by: 20) {
                #expect(await at(x, 22) == .arrow, "over the labels: \(x)")
            }
            let text = window.stage.input.text, line = text.convert(text.bounds, to: window.stage)
            #expect(await at(8, line.midY - input.minY) == .iBeam, "before the text")
            #expect(await at(input.width - 6, line.midY - input.minY) == .iBeam, "after it")
            for x in stride(from: 12.0, to: input.width - 8, by: 20) {
                #expect(await at(x, input.height - 20) == .arrow, "over the buttons: \(x)")
            }
            shell.input?.sharedTabs = []
            await window.rest()
            #expect(await at(8, 26) == .iBeam, "the labels are gone")
            shell.ai.set(.none)
            await window.rest()
            let plain = window.stage.input.frame
            #expect(await shape(at: CGPoint(x: plain.minX + 8, y: plain.midY), pointer) == .iBeam)
            #expect(await shape(at: CGPoint(x: plain.maxX - 30, y: plain.midY), pointer) == .arrow, "over the button")
        }

        @Test func `what lies on a page decides the shape, and the page only where it can be clicked`() async throws {
            _ = await page("bay")
            shell.openBar(.commands, from: .keyboard)
            await window.rest()
            let pointer = RealPointer(in: window)
            let bar = try #require(all(HostView<AnyView>.self).first { $0.name == "CommandBarView" }?.clickArea?())
            // Below the field for the words.
            #expect(await shape(at: CGPoint(x: bar.midX, y: bar.maxY - 12), pointer) == .arrow)
            let content = try #require(window.contentView), page = try #require(store.activePage?.engine.view)
            let beside = CGPoint(x: layout.page.minX + 40, y: content.bounds.height - layout.page.maxY + 40)
            let hit = try #require(content.hitTest(content.superview!.convert(beside, from: nil)))
            #expect(hit === page && PointerLook.shape(of: hit, at: beside) == nil, "the page says it itself")
        }
    }
}
