import CSelancarBridge
import Foundation
import SelancarEngine

/// Chromium 160 knows WebMCP as `document.modelContext`, and gives it out through its DevTools domain "WebMCP". Look at
/// this file and at chromium/selancar/bridge/offers.cc with every new version.
extension ChromiumPage: @MainActor OfferingPage {
    /// Longer ones are left out as a whole. A schema that is cut is none.
    private static let longestSchema = 20_000

    func offers() async -> [PageOffer] {
        guard let json = try? await answer({ bridge.page_offers(id, $0, $1) }),
            let list = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]]
        else { return [] }
        return list.compactMap(Self.offer)
    }

    private static func offer(_ said: [String: Any]) -> PageOffer? {
        guard let id = said["toolId"] as? String, let name = said["name"] as? String else { return nil }
        let schema = (said["inputSchema"] as? [String: Any]).map(text) ?? ""
        guard schema.utf8.count <= longestSchema else { return nil }
        var offer = PageOffer(
            id: id, name: name, description: String((said["description"] as? String ?? "").prefix(4000)), schema: schema)
        let hints = said["annotations"] as? [String: Any] ?? [:]
        offer.saysReading = hints["readOnly"] as? Bool ?? false
        offer.isConsequential = hints["consequential"] as? Bool ?? false
        offer.isDebugging = hints["debugging"] as? Bool ?? false
        offer.isForm = said["backendNodeId"] != nil
        offer.sends = hints["autosubmit"] as? Bool ?? false
        return offer
    }

    func use(offer: String, input: String) async throws -> PageOfferAnswer {
        let json = try await answer { bridge.page_use_offer(id, offer, input, $0, $1) }
        let said = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] ?? [:]
        let isDone = said["status"] as? String == "Completed"
        return PageOfferAnswer(isDone: isDone, text: (isDone ? said["output"].map(Self.text) : said["error"] as? String) ?? "")
    }

    func stopOffer(tellsPage: Bool) { bridge.page_stop_offer(id, tellsPage) }

    private static func text(_ value: Any) -> String {
        if let text = value as? String { return text }
        let options: JSONSerialization.WritingOptions = [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes]
        guard JSONSerialization.isValidJSONObject([value]),
            let data = try? JSONSerialization.data(withJSONObject: value, options: options)
        else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
