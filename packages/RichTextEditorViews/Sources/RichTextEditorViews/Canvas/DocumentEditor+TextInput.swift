import Foundation
import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    func text(inGlobalRange lo0: Int, _ hi0: Int) -> String {
        let lo = clampGlobal(min(lo0, hi0)), hi = clampGlobal(max(lo0, hi0))
        var result = ""
        forEachTextRange(from: lo, to: hi) { region, range in
            result += region.text(in: range)
        }
        return result
    }

    func replace(globalRange r: (Int, Int), withText text: String) {
        insert(text, replacing: NSRange(location: min(r.0, r.1), length: abs(r.1 - r.0)))
    }

    public var selectedGlobalRange: (Int, Int) {
        get { (anchor, head) }
        set { setSelection(from: newValue.0, to: newValue.1) }
    }

    func firstRenderableGlobal() -> Int { allLeafRegions().first?.globalStart ?? 0 }
    func lastRenderableGlobal() -> Int { allLeafRegions().last.map { $0.globalStart + $0.length } ?? documentSize }

    func caretRect(forGlobal pos0: Int) -> CGRect {
        if tableSelection != nil { return .zero }
        let pos = clampGlobal(pos0)
        if let (r, local) = leafRegion(containingGlobal: pos) {
            var rect = r.layout.caretRect(atOffset: local).offsetBy(dx: r.canvasOrigin.x, dy: r.canvasOrigin.y)
            if r.layout.length == 0 {
                switch r.ref {
                case .quoteAuthor, .pullQuote:
                    rect.origin.x = r.canvasOrigin.x + r.layout.flow.width / 2
                case .paragraph(let id):
                    let paragraph = root.fields[.init(id: id, field: .text)]
                    rect.origin.x = r.canvasOrigin.x + (paragraph?.emptyLineCaretOffset(width: r.layout.flow.width, styleSheet: mapper.styleSheet) ?? 0)
                default: break
                }
            }
            return rect
        }
        for box in boxes where pos >= box.start && pos < box.start + box.size {
            switch box.content {
            case .buttons(let pills, _):
                let index = pos - box.start - 1
                guard pills.indices.contains(index) else { return CGRect(x: box.frame.minX, y: box.frame.minY, width: 2, height: box.frame.height) }
                let pill = pills[index].offsetBy(dx: box.frame.minX, dy: box.frame.minY)
                return CGRect(x: pill.maxX + 1, y: pill.minY, width: 2, height: pill.height)
            case .media(let area, _, _) where pos == box.start:
                return CGRect(x: box.frame.minX, y: box.frame.minY + area.minY, width: 2, height: area.height)
            default: break
            }
        }
        return .zero
    }

    public func commitText(_ text: String) { apply(editor?.commitText(text), committing: true) }

    public func insert(_ text: String, replacing replacementRange: NSRange) {
        if replacementRange.location == NSNotFound { return commitText(text) }
        apply(editor?.commitText(text, replacing: clampedTextInputRange(replacementRange)), committing: true)
    }

    public func mark(_ text: String, selecting selectedRange: NSRange, replacing replacementRange: NSRange) {
        let replacement = replacementRange.location == NSNotFound ? nil : clampedTextInputRange(replacementRange)
        apply(editor?.markText(text, selected: selectedRange, replacing: replacement))
    }

    public func unmark() {
        guard hasMarkedText() else { return }
        apply(editor?.unmarkText(), reporting: false)
        needsDisplay = true
    }

    func cancelMarkedText() { apply(editor?.discardMarkedText()) }
    func hasMarkedText() -> Bool { marked != nil }
    public var markedRange: NSRange { marked ?? NSRange(location: NSNotFound, length: 0) }
    public var selection: NSRange { NSRange(location: selFrom, length: selTo - selFrom) }

    public func substring(in proposedRange: NSRange) -> (text: NSAttributedString, range: NSRange)? {
        let range = clampedTextInputRange(proposedRange)
        return (NSAttributedString(string: text(inGlobalRange: range.location, NSMaxRange(range))), range)
    }

    public func rect(for proposedRange: NSRange) -> (rect: NSRect, range: NSRange)? {
        let range = clampedTextInputRange(proposedRange)
        let rect = selectionRects(globalFrom: range.location, globalTo: NSMaxRange(range)).first ?? caretRect(forGlobal: range.location)
        return (rect, range)
    }

    private func clampedTextInputRange(_ proposedRange: NSRange) -> NSRange {
        let start = clampGlobal(proposedRange.location)
        let length = min(max(0, proposedRange.length), documentSize - start)
        return NSRange(location: start, length: length)
    }

    public func index(at point: NSPoint) -> Int { closestGlobalPosition(to: point) }
}
