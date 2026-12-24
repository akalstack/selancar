import CSelancarBridge
import CoreGraphics
import Foundation
import SelancarEngine

/// What sites want to see, and what they see, in all profiles.
final class ChromiumSharing {
    private var questions: [UInt64: ShareQuestion] = [:]
    private var shares: [UInt64: PageShare] = [:]

    private struct About: Decodable {
        let site: String
        let kinds: [Int]
        let sound: Bool
        let screenSound: Bool
    }

    func asks(_ page: ChromiumPage?, _ id: UInt64, _ about: String, _ bridge: SelancarEngine) {
        guard let page, let about = try? JSONDecoder().decode(About.self, from: Data(about.utf8)) else {
            return bridge.share_answer(id, nil, false)
        }
        let question = ShareQuestion(
            site: about.site, kinds: about.kinds.compactMap(ShareKind.init), takesSound: about.sound,
            takesScreenSound: about.screenSound
        ) {
            bridge.share_list(id, $0.known)
        } answer: { [weak self] answer in
            self?.questions[id] = nil
            switch answer {
            case .source(let source, let sound): bridge.share_answer(id, source.id, sound)
            case .tab(let tab as ChromiumPage, let sound): bridge.share_answer(id, "tab:\(tab.id)", sound)
            case .no, .tab: bridge.share_answer(id, nil, false)
            }
        }
        questions[id] = question
        guard let delegate = page.delegate else { return question.answer(.no) }
        delegate.page(page, asksToSee: question)
    }

    func found(_ id: UInt64, _ kind: SelancarShareKind, _ list: String) {
        guard let kind = ShareKind(rawValue: Int(kind.rawValue)),
            let all = try? JSONDecoder().decode([ShareSource].self, from: Data(list.utf8))
        else { return }
        if questions[id]?.sources[kind] != all { questions[id]?.sources[kind] = all }
    }

    func picture(_ id: UInt64, _ source: String, _ picture: CGImage?) { questions[id]?.pictures[source] = picture }

    func ended(question id: UInt64) { questions.removeValue(forKey: id)?.end() }

    func began(_ id: UInt64, _ kind: SelancarShareKind, page: ChromiumPage?, tab: ChromiumPage?, _ bridge: SelancarEngine) {
        let share = PageShare(id: id, kind: ShareKind(rawValue: Int(kind.rawValue)) ?? .screen, page: page, tab: tab) {
            bridge.share_stop(id)
        }
        shares[id] = share
        if let page { page.delegate?.page(page, sees: share) }
    }

    func ended(_ id: UInt64) { shares.removeValue(forKey: id)?.end() }
}

extension ShareKind {
    fileprivate var known: SelancarShareKind { SelancarShareKind(UInt32(rawValue)) }
}
