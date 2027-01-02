import Foundation
import RichTextEditorCore

@available(macOS 12, *)
public struct CharacterFormatState: Equatable {
    public var bold = false
    public var italic = false
    public var strikethrough = false
    public var underline = false
    public var inlineCode = false
    public var spoiler = false
    public init() {}
}

@available(macOS 12, *)
extension DocumentEditor {
    private func toggle(_ key: WritableKeyPath<CharacterAttributes, Bool>) {
        if isCollapsedTextCaret {
            guard var typing else { return }
            typing[keyPath: key].toggle()
            apply(editor?.type(as: typing))
        } else if var targets = editor?.selectionTargets(), !targets.isEmpty {
            let enabled = !targets.allSatisfy { $0.shows(key) }
            for index in targets.indices { targets[index].attributes[keyPath: key] = enabled }
            apply(editor?.restyle(targets))
        }
    }

    public func toggleBold() { toggle(\.bold) }
    public func toggleItalic() { toggle(\.italic) }
    public func toggleStrikethrough() { toggle(\.strikethrough) }
    public func toggleUnderline() { toggle(\.underline) }
    public func toggleSpoiler() { toggle(\.spoiler) }
    public func toggleInlineCode() { toggle(\.inlineCode) }

    public func currentCharacterFormatState() -> CharacterFormatState {
        let targets = isCollapsedTextCaret ? [] : editor?.selectionTargets() ?? []
        func enabled(_ key: KeyPath<CharacterAttributes, Bool>) -> Bool {
            if isCollapsedTextCaret { return typing?[keyPath: key] == true }
            return !targets.isEmpty && targets.allSatisfy { $0.shows(key) }
        }
        var state = CharacterFormatState()
        state.bold = enabled(\.bold)
        state.italic = enabled(\.italic)
        state.strikethrough = enabled(\.strikethrough)
        state.underline = enabled(\.underline)
        state.inlineCode = enabled(\.inlineCode)
        state.spoiler = enabled(\.spoiler)
        return state
    }
}

@available(macOS 12, *)
private extension RustBlockEditor.Target {
    func shows(_ key: KeyPath<CharacterAttributes, Bool>) -> Bool {
        attributes[keyPath: key] || (key == \.bold && shownBold) || (key == \.italic && shownItalic)
    }
}
