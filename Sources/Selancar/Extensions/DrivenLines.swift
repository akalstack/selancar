import SelancarCore
import SelancarEngine
import SwiftUI

/// Above a page that an extension controls: which one, and a button that ends it at once. Nothing else covers it, and
/// closing the panel of the extension does not take it away.
struct DrivenLines: View {
    let shell: ShellModel
    private static let height: CGFloat = 44
    private static let widest: CGFloat = 460

    struct Place: Identifiable {
        let tab: TabID
        let driver: PageDriver
        let frame: CGRect
        var id: TabID { tab }
    }

    static func places(in layout: ShellLayout, shell: ShellModel) -> [Place] {
        shell.drivenPages.map { tab, driver in
            let area = shell.pageForTools(layout, tab), width = max(0, min(widest, area.width - 24))
            return Place(
                tab: tab, driver: driver,
                frame: CGRect(x: area.midX - width / 2, y: area.minY + 12, width: width, height: height))
        }
    }

    var body: some View {
        let _ = WorkCount.built("DrivenLines")
        GeometryReader { window in
            let layout = shell.layout(in: window.size)
            ForEach(Self.places(in: layout, shell: shell)) { place in
                line(place).frame(width: place.frame.width, height: place.frame.height)
                    .position(x: place.frame.midX, y: place.frame.midY)
                    .transition(.opacity)
            }
        }
        .transaction(value: shell.store.activeID) { $0.animation = nil }
    }

    private func line(_ place: Place) -> some View {
        let driver = place.driver
        return HStack(spacing: 4) {
            DriverIcon(shell: shell, driver: driver, size: 18).padding(.trailing, 6)
            Text(
                driver.state == .began
                    ? say("\(driver.name) is controlling this tab") : say("\(driver.name) wants to control this tab again")
            )
            .words(13).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            switch driver.state {
            case .began: NoticeButton(title: say("Stop"), isMain: true) { shell.stopDriving(place.tab) }
            case .wanted:
                NoticeButton(title: say("Not Now"), isMain: false) { shell.stopDriving(place.tab) }
                NoticeButton(title: say("Allow"), isMain: false) { shell.allowDriving(place.tab) }
            }
        }
        .padding(.leading, 14).padding(.trailing, 8).frame(maxHeight: .infinity)
        .environment(\.isFloating, true)
        .background(FloatingPanel(shape: Rounded(Theme.sheetRadius)))
        .accessibilityElement(children: .contain)
        // Its name is written by the extension, so it is read once and never again and again.
        .onAppear { if driver.state == .began { shell.announce(say("\(driver.name) is controlling this tab")) } }
    }
}

struct DriverIcon: View {
    let shell: ShellModel
    let driver: PageDriver
    let size: CGFloat

    var body: some View {
        let button =
            shell.extensions.buttons.first { $0.id == driver.id }
            ?? ExtensionButton(id: driver.id, name: driver.name, tooltip: driver.name, isEnabled: true, icon: nil)
        ExtensionIcon(button: button, size: size)
    }
}

/// On the icon of a tab.
struct DriverMark: View {
    let shell: ShellModel
    let driver: PageDriver

    var body: some View { DriverIcon(shell: shell, driver: driver, size: 11) }
}
