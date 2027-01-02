import Colors; import Foundation; import LoomApp; import LoomTelegram; import PlatformServices
import RichTextEditorCore

@available(macOS 12, *)
public struct RichTextEditorMenuRequest {
    public static let document = "rich.editor.menu"
    public static var bundle: Bundle { .module }

    public let facts: Value
    public let event: PlatformInputEvent
    public let pick: (String) -> Void
}

@available(macOS 12, *)
private struct EditMenuFacts: LoomEncodableRecord {
    let kind = "edit"
    let selection: Bool
    let canLookUp = Platform.current.application.canShowDefinition
    let canShare = Platform.current.sharing.isAvailable
    let canPaste: Bool
    let hasText: Bool
}

@available(macOS 12, *)
extension DocumentCanvasSession {
    func presentContextMenu(for event: PlatformInputEvent) {
        if tableSelection != nil {
            guard let facts = tableMenuFacts() else { return }
            presentMenu(facts, event: event) { [weak self] id in self?.performTableMenuAction(id) }
            return
        }

        let pointInWindow = event.locationInWindow
        let p = canvasPoint(fromWindow: pointInWindow)
        placeCaretForContextClick(at: p)

        if let handler = contextMenuRequested {
            if handler(p, mediaContext(atCanvasPoint: p), hasSelection, event) { return }
        }

        let facts = EditMenuFacts(selection: hasSelection, canPaste: pasteboard.hasStrings, hasText: documentSize > 0)
        presentMenu(facts, event: event) { [weak self] id in self?.performEditMenuAction(id, at: pointInWindow) }
    }

    func presentMenu(_ facts: any LoomValueConvertible, event: PlatformInputEvent, pick: @escaping (String) -> Void) {
        menuPresenter?(RichTextEditorMenuRequest(facts: facts.loomValue, event: event, pick: pick))
    }

    func performEditMenuAction(_ id: String, at pointInWindow: CGPoint) {
        switch id {
        case "cut": cut()
        case "copy": copySelectionToPasteboard()
        case "paste": pasteFromPasteboard()
        case "selectAll": selectAllText()
        case "bold": toggleBold()
        case "italic": toggleItalic()
        case "underline": toggleUnderline()
        case "lookUp": lookUpSelection()
        case "share": shareSelection(at: pointInWindow)
        default: break
        }
    }

    func handleButtonClickIfNeeded(at point: CGPoint, event: PlatformInputEvent? = nil) -> Bool {
        let rows = boxes.filter { root.buttonRows[$0.id] != nil }
        if let index = editor?.menuButton(at: point) ?? nil, rows.indices.contains(index), let row = root.buttonRows[rows[index].id] {
            if let event = event ?? Platform.current.input.currentEvent { presentButtonRowMenu(for: row, event: event) }
            return true
        }

        guard let buttonEditRequested else { return false }
        if let hit = editor?.buttonRowPill(at: point) ?? nil, rows.indices.contains(hit.block),
           let row = root.buttonRows[rows[hit.block].id], row.buttons.indices.contains(hit.index) {
            let index = hit.index
            setCaret(global: rows[hit.block].start + 1 + index)
            let rowID = row.id
            let clicked = row.buttons[index]
            buttonEditRequested(clicked, true) { [weak self] updated in
                guard let self, let liveRow = self.root.buttonRows[rowID],
                      let live = self.liveIndex(of: clicked, clickedAt: index, in: liveRow) else { return }
                self.apply(self.editor?.replaceButton(row: rowID, index: live, with: updated))
            }
            return true
        }

        guard let (attachment, position) = inlineButton(atCanvasPoint: point) else { return false }
        setCaret(global: position + 1)
        let clicked = attachment.button
        buttonEditRequested(clicked, false) { [weak self] updated in
            self?.replaceInlineButton(at: position, matching: clicked, with: updated)
        }
        return true
    }

    func presentButtonRowMenu(for row: ButtonRowBlock, event: PlatformInputEvent) {
        let rowID = row.id
        let alignments: [ButtonRowAlignment: String] = [.justify: "justify", .left: "left", .center: "center", .right: "right"]
        let facts = ["kind": "buttonRow", "alignment": alignments[row.alignment] ?? "justify"]
        presentMenu(facts, event: event) { [weak self] id in
            guard let self else { return }
            switch id {
            case "add": self.requestNewButton(forRow: rowID)
            case "delete": self.deleteButtonRow(rowID: rowID)
            default:
                if let alignment = alignments.first(where: { $0.value == id })?.key {
                    self.setButtonRowAlignment(rowID: rowID, alignment)
                }
            }
        }
    }
}

@available(macOS 12, *)
extension DocumentCanvasSession {
    func allowsCommand(named name: String) -> Bool? {
        switch name {
        case "copy:", "cut:": return editor?.allows(.copy) == true
        case "paste:": return pasteboard.hasStrings || hostPasteFallback != nil
        case "selectAll:": return editor?.allows(.selectAll) == true
        case "undo:": return editor?.allows(.undo) == true
        case "redo:": return editor?.allows(.redo) == true
        default: return nil
        }
    }

    #if os(macOS) && !LOOM_PORTABLE
    public func allowsCommand(_ action: Selector) -> Bool? { allowsCommand(named: NSStringFromSelector(action)) }
    public func performCommand(_ action: Selector, sender: Any?) -> Bool { performCommand(NSStringFromSelector(action)) }
    #else
    public var string: String { text(inGlobalRange: 0, documentSize) }
    public func select(_ range: NSRange) { accessibilitySelect(range) }
    public func paste(_ text: String) { insert(text, replacing: NSRange(location: NSNotFound, length: 0)) }
    #endif

    public func performCommand(_ name: String) -> Bool {
        let isVertical = name.contains("Up") || name.contains("Down")
        if isVertical { layoutSubtreeIfNeeded() }
        let goal = isVertical ? verticalGoal ?? caretRect(forGlobal: head).midX : nil
        defer { verticalGoal = goal }
        switch name {
        case "cancelOperation:":
            guard hasMarkedText() else { return false }
            cancelMarkedText()
        case "undo:": apply(editor?.undo())
        case "redo:": apply(editor?.redo())
        case "copy:": copySelectionToPasteboard()
        case "cut:": cut()
        case "paste:": pasteFromPasteboard()
        case "selectAll:": selectAllText()
        case "blockQuote:": apply(editor?.quoteMenu(.quote))
        case "pullQuote:": apply(editor?.quoteMenu(.pullQuote))
        case "codeBlock:": apply(editor?.quoteMenu(.codeBlock))
        case "toggleBoldface:": toggleBold()
        case "toggleItalics:": toggleItalic()
        case "toggleUnderline:": toggleUnderline()
        case "insertNewline:": insertNewline()
        case "deleteBackward:": performDeleteBackward()
        case "deleteForward:": performDeleteForward()
        case "insertTab:", "insertBacktab:": apply(editor?.tab(backwards: name == "insertBacktab:"))
        default:
            let extending = name.hasSuffix("AndModifySelection:")
            let deleting = name.hasPrefix("delete")
            let command = name.replacingOccurrences(of: "AndModifySelection:", with: ":").replacingOccurrences(of: "delete", with: "move")
            let movement: RustBlockEditor.Movement
            switch command {
            case "moveLeft:": movement = .left
            case "moveRight:": movement = .right
            case "moveUp:", "moveDown:":
                moveVertically(down: command == "moveDown:", extending: extending)
                return true
            case "pageUp:", "pageDown:":
                let target = pagePosition(down: command == "pageDown:")
                setSelection(from: extending ? anchor : target, to: target)
                return true
            case "moveWordLeft:", "moveWordBackward:": movement = .wordLeft
            case "moveWordRight:", "moveWordForward:":
                if tokenizer.system == .windows, let target = tokenizer.wordBoundary(fromGlobal: head, forward: true) {
                    if deleting { apply(editor?.delete(upTo: target, forward: true)) }
                    else { setSelection(from: extending ? anchor : target, to: target) }
                    return true
                }
                movement = tokenizer.system == .windows ? .right : .wordRight
            case "moveParagraphBackward:": movement = .paragraphBackward
            case "moveToNextParagraph:": movement = .paragraphForward
            case "moveToBeginningOfDocument:": movement = .documentStart
            case "moveToEndOfDocument:": movement = .documentEnd
            case "moveToLeftEndOfLine:", "moveToBeginningOfLine:", "moveToRightEndOfLine:", "moveToEndOfLine:":
                let forward = command == "moveToRightEndOfLine:" || command == "moveToEndOfLine:"
                if deleting {
                    let place = tokenizer.lineBoundary(fromGlobal: head, forward: forward) ?? head
                    apply(editor?.delete(upTo: place, forward: forward))
                } else {
                    apply(editor?.moveAlongLine(forward: forward, extending: extending, lineStarts: lineStarts))
                }
                return true
            default: return false
            }
            if deleting {
                apply(editor?.delete(to: movement, forward: name.hasSuffix("Forward:") || name.hasPrefix("deleteToEnd")))
            } else {
                apply(editor?.move(movement, extending: extending))
            }
        }
        return true
    }

    private func pagePosition(down: Bool) -> Int {
        let caret = caretRect(forGlobal: head), distance = max(caret.height, visibleRect.height - caret.height)
        let y = caret.midY + (down ? distance : -distance)
        guard (0..<documentHeight).contains(y) else { return down ? lastRenderableGlobal() : firstRenderableGlobal() }
        return closestGlobalPosition(to: CGPoint(x: verticalGoal ?? caret.midX, y: y))
    }
}
