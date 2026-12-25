import SelancarAssistant
import SelancarCore
import SwiftUI

/// Right above the input of the list: up to three skills that fit the page in view, or the one question everybody has.
/// All others are behind "/".
struct AskRow: View {
    let shell: ShellModel
    let chats: ChatController
    static let most = 3

    private struct Idea: Identifiable {
        let title: String
        var help = ""
        var isSample = false
        let use: () -> Void
        var id: String { title }
    }

    private var ideas: [Idea] {
        guard chats.core != nil else {
            let asked = Set(chats.recentChats.map(\.title))
            return DemoAssistant.suggestions.filter { !asked.contains($0) }.prefix(1).map { question in
                Idea(title: question, isSample: true) { shell.ask(question) }
            }
        }
        guard shell.pageIsForAI, shell.input?.includesPage == true else { return [] }
        let skills = shell.offeredSkills.prefix(Self.most).map { skill in
            Idea(title: skill.title, help: skill.about) { shell.ask("", following: skill) }
        }
        let question = say("Summarize this page")
        return skills.isEmpty ? [Idea(title: question) { shell.ask(question) }] : skills
    }

    var body: some View {
        let _ = WorkCount.built("AskRow")
        let ideas = ideas
        if !ideas.isEmpty {
            // Never a second line. What has no room is behind "/" like the rest.
            ViewThatFits(in: .horizontal) {
                ForEach((1...ideas.count).reversed(), id: \.self) { count in row(ideas.prefix(count)) }
                row(ideas.prefix(1), isShort: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.top, 8)
        }
    }

    private func row(_ ideas: ArraySlice<Idea>, isShort: Bool = false) -> some View {
        HStack(spacing: 8) {
            ForEach(ideas) { idea in
                Chip(title: idea.title, isSample: idea.isSample, action: idea.use)
                    .fixedSize(horizontal: !isShort, vertical: false)
                    .help(idea.help)
                    .contextMenu { Button(say("Hide Suggestions")) { shell.hideSuggestions() } }
            }
        }
    }
}

extension ShellModel {
    /// The same switch as in Settings.
    func hideSuggestions() {
        withAnimation(motion.fade) { ai.set(.suggestions, false) }
        notify(Notice(text: say("Suggestions are hidden. Settings > AI brings them back."), kind: "suggestions"))
    }
}

private struct Chip: View {
    let title: String
    let isSample: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle().fill(Theme.accent).frame(width: 7, height: 7)
                Text(title).words(13).foregroundStyle(Theme.ink).lineLimit(1)
                if isSample { DemoTag() }
            }
            .padding(.leading, 13).padding(.trailing, isSample ? 8 : 13).frame(height: 34)
            .background(Rounded(11).fill(Theme.surface.opacity(0.6)))
            .background(Rounded(11).fill(isHovering ? Theme.hover : Theme.field))
            .overlay(Rounded(11).strokeBorder(Theme.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .onHover { isHovering = $0 }
    }
}
