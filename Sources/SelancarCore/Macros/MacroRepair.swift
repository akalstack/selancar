import Foundation

/// The smallest change that lets a macro go on, from what AI or the person did in place of a step. A suggestion: nothing
/// changes before somebody says yes.
public struct MacroRepair: Equatable, Sendable, Identifiable {
    public static let mostInstead = 3
    public let old: Macro
    public let new: Macro
    /// The step that found nothing.
    public let index: Int
    public var id: Macro.ID { old.id }
    /// As sentences, to be read beside each other.
    public var before: String { old.steps[index].words() }
    public var after: String {
        new.steps[index...(index + new.steps.count - old.steps.count)].map { $0.words() }.joined(separator: ", then ")
    }

    /// - Parameter did: What was done instead, one after the other.
    /// - Returns: Nil when that says nothing about the step, or would change nothing.
    public init?(_ macro: Macro, at index: Int, did: [MacroAct]) {
        guard macro.steps.indices.contains(index), (1...Self.mostInstead).contains(did.count), let last = did.last,
            let was = macro.steps[index].act.target, let now = last.target, !now.isEmpty
        else { return nil }
        // Something else was done than the step does, so it stands for nothing.
        guard Self.kind(last) == Self.kind(macro.steps[index].act), did.dropLast().allSatisfy({ Self.kind($0) == .click }) else {
            return nil
        }
        var target = now
        // It keeps the old names: a site often shows both for a while, or the old one in another language.
        let old = was.names.filter { !now.names.contains($0) }
        target.names = Array((now.names + old).prefix(MacroRules.mostNames))
        var act = macro.steps[index].act
        act.target = target
        var steps = macro.steps
        steps[index].act = act
        steps.insert(contentsOf: did.dropLast().map { MacroStep($0) }, at: index)
        var new = macro
        new.steps = steps
        guard was != target || did.count > 1, steps.count <= MacroRules.mostSteps else { return nil }
        (self.old, self.new, self.index) = (macro, new, index)
    }

    private enum Kind { case click, type, choose, other }
    private static func kind(_ act: MacroAct) -> Kind {
        switch act {
        case .click: .click
        case .type: .type
        case .choose: .choose
        default: .other
        }
    }
}
