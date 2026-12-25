import SelancarEngine

/// When a page has something to show. Until then a new tab keeps its ground, so nothing white or empty comes in between.
extension PageModel {
    /// Returns also when something lies over the page instead, such as a message.
    func hasFirstPicture() async {
        var quiet = 0, empty = 0
        while !Task.isCancelled, trouble == nil {
            if !isLoading {
                if document != nil { break }
                // A file that is downloaded leaves no page.
                quiet += 1
                if quiet > 12 { return }
            } else if document != nil {
                // Some pages load for a long time and stay empty. That is how they are, then.
                empty += 1
                if await isPainted || empty > 120 { break }
            }
            try? await Task.sleep(for: .milliseconds(25))
        }
        await engine.didRenderCurrentSize()
    }

    /// Words, a picture or something drawn. A document that is only there is still white.
    private var isPainted: Bool {
        get async {
            guard let actions = engine as? any PageActions else { return true }
            return (try? await actions.run(Self.isPaintedScript, [:])) == "true"
        }
    }

    private static let isPaintedScript =
        "return String(performance.getEntriesByType('paint').some(one => one.name === 'first-contentful-paint'));"
}
