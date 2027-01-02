import Foundation
import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    public func insertButtonRow(with button: ButtonRef = ButtonRef(label: [], action: .url(""))) {
        apply(editor?.insertButtonRow(with: button))
    }

    public var canInsertButtonRow: Bool { editor?.allows(.buttonRow) == true }
    public var canInsertInlineButton: Bool { editor?.allows(.inlineButton) == true }

    public func insertInlineButton(with button: ButtonRef) {
        apply(editor?.insertInlineButton(with: button))
    }

    func replaceInlineButton(at pos: Int, matching expected: ButtonRef? = nil, with button: ButtonRef?) {
        guard let (region, local) = leafRegion(containingGlobal: pos),
              local < region.layout.attributedString.length,
              let attachment = ButtonTextAttachment.attribute(region.layout.attributedString.attribute(.attachment, at: local, effectiveRange: nil))
        else { return }
        if let expected, attachment.button != expected { return }
        apply(editor?.replaceAtom(at: pos, with: button.map { CharacterAttributes(button: $0) }))
    }

    func requestNewButton(forRow rowID: BlockID) {
        guard let buttonEditRequested else { return }
        buttonEditRequested(ButtonRef(label: [], action: .url("")), true) { [weak self] updated in
            guard let self, let updated else { return }
            self.apply(self.editor?.appendButton(updated, row: rowID))
        }
    }

    func liveIndex(of clicked: ButtonRef, clickedAt index: Int, in row: ButtonRowBlock) -> Int? {
        if row.buttons.indices.contains(index), row.buttons[index] == clicked { return index }
        return row.buttons.firstIndex(of: clicked)
    }

    func setButtonRowAlignment(rowID: BlockID, _ alignment: ButtonRowAlignment) {
        apply(editor?.setButtonRowAlignment(rowID: rowID, alignment))
    }

    func deleteButtonRow(rowID: BlockID) { apply(editor?.deleteButtonRow(rowID: rowID)) }

    func inlineButton(atCanvasPoint point: CGPoint) -> (attachment: ButtonTextAttachment, position: Int)? {
        for region in allLeafRegions() {
            let attr = region.layout.attributedString
            var found: (ButtonTextAttachment, Int)?
            attr.enumerateAttribute(.attachment, in: NSRange(location: 0, length: attr.length), options: []) { value, range, stop in
                guard let attachment = ButtonTextAttachment.attribute(value),
                      let box = region.layout.selectionRects(start: range.location, end: range.location + 1).first
                else { return }
                let canvasRect = box.offsetBy(dx: region.canvasOrigin.x, dy: region.canvasOrigin.y)
                if canvasRect.contains(point) {
                    found = (attachment, region.globalStart + range.location)
                    stop.pointee = true
                }
            }
            if let found { return found }
        }
        return nil
    }
}
