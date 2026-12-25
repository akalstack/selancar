import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

struct SiteDevicesTests {
    private let all = PageDevices(
        cameras: [.init(id: "c1", name: "Built-in"), .init(id: "c2", name: "Desk")],
        microphones: [.init(id: "default", name: "Built-in")], speakers: [.init(id: "default", name: "Mac")])

    @Test func `a question shows only the kinds a site asks for, and begins with the one of the site`() throws {
        let desk = SiteDevice(id: "c2", name: "Desk")
        let devices = try #require(QuestionDevices([.camera], all, chosen: [.camera: desk]) { _ in .notDetermined })
        #expect(devices.kinds == [.camera] && devices.chosen == [.camera: "c2"])
        #expect(devices.changes.isEmpty && !devices.showsPicture)
        #expect(QuestionDevices([.location], all, chosen: [:]) == nil)
    }

    @Test func `one that is not plugged in gives way without being forgotten`() throws {
        let gone = SiteDevice(id: "c9", name: "Office")
        let devices = try #require(QuestionDevices([.camera], all, chosen: [.camera: gone]) { _ in .authorized })
        #expect(devices.chosen == [.camera: "c1"] && devices.changes.isEmpty)
    }

    @Test func `only what the person changed is kept`() throws {
        let devices = try #require(QuestionDevices([.camera, .microphone], all, chosen: [:]) { _ in .notDetermined })
        devices.choose("c2", .camera)
        #expect(devices.changes.map(\.1) == [SiteDevice(id: "c2", name: "Desk")])
    }

    @Test func `it says when macOS is the one that says no, and has room for it`() throws {
        let free = try #require(QuestionDevices([.camera, .microphone], all, chosen: [:]) { _ in .notDetermined })
        let blocked = try #require(QuestionDevices([.camera, .microphone], all, chosen: [:]) { _ in .denied })
        #expect(free.blocked.isEmpty && blocked.blockedText == "macOS blocks the camera and the microphone for Selancar.")
        #expect(abs(blocked.height - free.height - QuestionDevicesView.blocked) < 0.5, "\(blocked.height) and \(free.height)")
    }

    @Test func `the panel names the speaker of the system when none was chosen`() {
        var used = SitePanelModel.UsedDevices(all: all, used: .init(microphones: ["default"]))
        #expect(used.kinds == [.microphone, .speaker] && used.id(.speaker) == "default")
        used.set("c2", .camera)
        #expect(used.kinds == [.camera, .microphone, .speaker])
    }
}
