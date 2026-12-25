// Says whether macOS lets an app open the folder of another browser, and how long a yes lasts. It opens the folder and
// closes it again. It reads no name, no file and no content, and saves nothing.
//
//   sh Tools/FolderAccess/make.sh && open "build/Folder Access.app"
//
// `open` matters: an app started from a terminal has the rights of the terminal.
import SwiftUI

struct Place: Identifiable {
    let name: String
    let path: String
    var id: String { path }
    var url: URL { URL.libraryDirectory.appending(path: path, directoryHint: .isDirectory) }

    var answer: String {
        let opened = open(url.path, O_RDONLY | O_DIRECTORY)
        if opened >= 0 {
            close(opened)
            return "Open"
        }
        return errno == ENOENT ? "Not on this Mac" : "Closed (\(String(cString: strerror(errno))))"
    }
}

struct Answers: View {
    private let places = [
        Place(name: "Safari", path: "Safari"),
        Place(name: "Safari, open tabs", path: "Containers/com.apple.Safari/Data/Library/Safari"),
        Place(name: "Chrome", path: "Application Support/Google/Chrome"),
        Place(name: "Brave", path: "Application Support/BraveSoftware/Brave-Browser"),
        Place(name: "Firefox", path: "Application Support/Firefox"),
    ]
    @State private var answers: [String: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("This opens each folder and closes it again. It reads nothing.").foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                ForEach(places) { place in
                    GridRow {
                        Text(place.name)
                        Text(answers[place.id] ?? "").foregroundStyle(.secondary).frame(width: 240, alignment: .leading)
                        Button("Allow Access…") { ask(place) }.disabled(answers[place.id]?.hasPrefix("Closed") != true)
                    }
                }
            }
            Button("Look Again", action: look)
        }
        .padding(20)
        .onAppear(perform: look)
    }

    private func look() { for place in places { answers[place.id] = place.answer } }

    private func ask(_ place: Place) {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories) = (false, true)
        (panel.directoryURL, panel.prompt) = (place.url, "Allow Access")
        _ = panel.runModal()
        look()
    }
}

struct FolderAccess: App {
    var body: some Scene {
        Window("Folder Access", id: "main") { Answers() }.windowResizability(.contentSize)
    }
}

FolderAccess.main()
