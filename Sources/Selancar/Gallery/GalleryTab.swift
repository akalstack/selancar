import AppKit
import SelancarCore
import SwiftUI

/// What the Gallery shows. It belongs to the tab, so it is as it was when the tab comes back into view.
@Observable
final class GalleryModel {
    fileprivate(set) var address = GalleryAddress.part(.discover)
    var query = ""
    /// Of the list in view. Nil is all of them.
    var category: String?
    /// The whole text of a skill.
    var showsText = false
    var isAddingConnector = false
    var asksAddress = false
    /// Counts up when the search should have the keyboard.
    fileprivate(set) var searches = 0
    /// What was opened from each page, so Back returns to that row.
    @ObservationIgnored private(set) var left: [GalleryAddress: String] = [:]
    @ObservationIgnored fileprivate var show: (GalleryAddress) -> Void = { _ in }

    init(_ address: GalleryAddress = .part(.discover)) { self.address = address }

    /// - Parameter row: Where in the page it was clicked.
    func open(_ address: GalleryAddress, from row: String? = nil) {
        if let row { left[self.address] = row }
        query = ""
        show(address)
    }

    /// The tab above that is marked, also on a page that was opened from it.
    var part: GalleryAddress.Part? {
        guard query.trimmed.isEmpty, case .part(let part) = address else { return nil }
        return part
    }
}

/// The Gallery as the page of a tab.
final class GalleryTab: OwnTab {
    let model = GalleryModel()

    init(in shell: ShellModel) {
        super.init(title: say("Gallery"))
        model.show = { [unowned self] in go(to: $0.url) }
        move(to: shell)
    }

    override func host(in shell: ShellModel) -> HostView<AnyView> {
        .of(GalleryView(shell: shell, model: model).environment(\.hasHoverLabels, false), shell.motion, shell.space.look)
    }

    override func address(of url: URL) -> URL? { GalleryAddress(url)?.url }

    override func arrive(at url: URL) {
        model.address = GalleryAddress(url) ?? .part(.discover)
        model.query = ""
        model.category = nil
        model.showsText = false
    }

    override var section: String? { if case .part(let part) = model.address { part.title } else { nil } }

    override func search() { model.searches += 1 }

    /// A key is typed there.
    override var mayBePictured: Bool { if case .item = model.address { false } else { true } }
}

extension ShellModel {
    var galleryTab: GalleryTab? { ownTab as? GalleryTab }

    /// - Parameter address: Nil leaves it where it is.
    func openGallery(_ address: GalleryAddress? = nil) {
        showOwnTab(\.galleryTab, new: (address ?? .part(.discover)).url, takesKeyboard: true) { shell in
            let model = shell.galleryTab?.model
            shell.claimGallery(model)
            if let address { model?.open(address) }
        }
    }
}
