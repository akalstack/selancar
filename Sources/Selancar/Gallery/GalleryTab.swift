import AppKit
import SelancarCore
import SwiftUI

/// What the Gallery shows. It belongs to the tab of Settings, so it is as it was when that comes back into view.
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
    /// What was opened from each page, so Back returns to that row.
    @ObservationIgnored private(set) var left: [GalleryAddress: String] = [:]
    @ObservationIgnored var show: (GalleryAddress) -> Void = { _ in }

    init(_ address: GalleryAddress = .part(.discover)) { self.address = address }

    /// - Parameter row: Where in the page it was clicked.
    func open(_ address: GalleryAddress, from row: String? = nil) {
        if let row { left[self.address] = row }
        query = ""
        show(address)
    }

    func arrive(at address: GalleryAddress) {
        self.address = address
        query = ""
        category = nil
        showsText = false
    }

    /// The kind that was chosen, which stays from one side to the other.
    var kind: GalleryAddress.Part? {
        switch address {
        case .part(let part) where part != .discover && part != .added: part
        case .yours(let part): part
        default: nil
        }
    }

    /// Nil on the page of one thing, and while something is searched.
    var part: GalleryAddress.Part? {
        guard query.trimmed.isEmpty else { return nil }
        return switch address {
        case .part(let part): part
        case .yours: .added
        default: nil
        }
    }
}

extension ShellModel {
    /// The Gallery is in view, as one of the pages of Settings.
    var gallery: GalleryModel? { settingsTab.flatMap { $0.model.page == .gallery ? $0.gallery : nil } }

    /// - Parameter address: Nil leaves it where it is.
    func openGallery(_ address: GalleryAddress? = nil, takesKeyboard: Bool = true) {
        showOwnTab(\.settingsTab, new: (address ?? .part(.discover)).url, takesKeyboard: takesKeyboard) { shell in
            guard let tab = shell.settingsTab else { return }
            shell.claimGallery(tab.gallery)
            if let address {
                tab.gallery.open(address)
            } else if tab.model.page != .gallery {
                tab.gallery.open(tab.gallery.address)
            }
        }
    }
}
