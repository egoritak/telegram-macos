import Foundation
import RichTextEditorCore

@available(macOS 12, *)
public enum ParagraphListSelection: Equatable {
    case none
    case marker(ListMarker)
    case mixed
}

@available(macOS 12, *)
public struct ParagraphFormatState: Equatable {
    public var style: ParagraphStyleName?
    public var list: ParagraphListSelection = .none
    public var alignment: TextAlignment?
    public var isPullQuote = false
}

@available(macOS 12, *)
extension DocumentEditor {
    public func currentParagraphFormatState() -> ParagraphFormatState {
        var state = ParagraphFormatState()
        var first = true
        let top = Set(order)
        for block in boxes where top.contains(block.id) {
            guard let paragraph = root.fields[.init(id: block.id, field: .text)], case .paragraph = paragraph.ref else { continue }
            if block.start > selTo { break }
            guard selFrom <= block.start + paragraph.layout.length, !hasSelection || selTo > block.start else { continue }
            let list = paragraph.list.map { ParagraphListSelection.marker($0.marker) } ?? .none
            let alignment = paragraph.paragraph.alignment
            state.style = first || state.style == paragraph.style ? paragraph.style : nil
            state.list = first || state.list == list ? list : .mixed
            state.alignment = first || state.alignment == alignment ? alignment : nil
            first = false
        }
        if case .pullQuote = leafRegion(containingGlobal: selFrom)?.region.ref { state.isPullQuote = true }
        return state
    }

    public func setParagraphStyle(_ name: ParagraphStyleName) { apply(editor?.setParagraphStyle(name)) }
    public func makeCodeBlock() { apply(editor?.makeCodeBlock()) }
    public func wrapInBlockQuote() { apply(editor?.makeQuote()) }
    public func makePullQuote() { apply(editor?.makePullQuote()) }
    public func setCodeBlockLanguage(_ language: String?) { apply(editor?.setCodeLanguage(language ?? "")) }

    private var codeBlock: BlockID? {
        switch leafRegion(containingGlobal: selFrom)?.region.ref {
        case .code(let id), .codeLanguage(let id): return id
        default: return nil
        }
    }

    public func isCaretInCodeBlock() -> Bool { codeBlock != nil }

    public func caretCodeBlockLanguage() -> String? {
        guard let codeBlock, let language = root.fields[.init(id: codeBlock, field: .language)] else { return nil }
        let value = language.layout.attributedString.string.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
