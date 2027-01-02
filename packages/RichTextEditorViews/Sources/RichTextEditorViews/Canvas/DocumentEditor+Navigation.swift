import Foundation
import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    public func moveCaretToEnd() { apply(editor?.move(.documentEnd, extending: false)) }

    func verticalPosition(from pos: Int, down: Bool) -> Int {
        if let row = boxes.lastIndex(where: { $0.start <= pos }), case .buttons = boxes[row].content, pos < boxes[row].start + boxes[row].size {
            let step = down ? 1 : -1
            for index in stride(from: row + step, to: down ? boxes.endIndex : -1, by: step) {
                let box = boxes[index]
                if case .buttons = box.content { return box.start + (down ? 1 : box.size - 2) }
                if down, case .media? = root.media[box.id] { return box.start }
                let fields = root.regions([box])
                if let text = down ? fields.first : fields.last { return text.globalStart + (down ? 0 : text.length) }
            }
            return pos
        }
        let caret = caretRect(forGlobal: pos)
        let step = max(caret.height, 16), x = verticalGoal ?? caret.midX
        let targetY = down ? caret.maxY + step / 2 : caret.minY - step / 2
        let snapped = closestGlobalPosition(to: CGPoint(x: x, y: targetY))
        func outside(_ frame: CGRect) -> Int {
            let y = down ? frame.maxY + step / 2 : frame.minY - step / 2
            let escaped = closestGlobalPosition(to: CGPoint(x: x, y: y))
            return escaped == pos ? snapped : escaped
        }

        if let active = activeTable(at: pos), let frame = boxes.first(where: { $0.id == active.box.id })?.frame {
            if snapped != pos, let target = activeTable(at: snapped), target.row == active.row, target.col == active.col {
                return snapped
            }
            let row = active.row + (down ? 1 : -1)
            if active.box.rows.indices.contains(row), active.box.rows[row].cells.indices.contains(active.col) {
                let cell = active.box.rows[row].cells[active.col]
                let field = down ? cell.blocks.first : cell.blocks.last
                if let box = boxes.first(where: { $0.id == field?.id }) {
                    let y = down ? box.frame.minY + step / 2 : box.frame.maxY - step / 2
                    return closestGlobalPosition(to: CGPoint(x: x, y: y))
                }
            }
            return outside(frame)
        }

        if snapped == pos, let owner = boxes.first(where: { caret.midY >= $0.frame.minY && caret.midY < $0.frame.maxY }) { return outside(owner.frame) }
        return snapped
    }

    func moveVertically(down: Bool, extending: Bool) {
        let target = verticalPosition(from: head, down: down)
        let here = caretRect(forGlobal: head), there = caretRect(forGlobal: target)
        let edge = down ? there.maxY <= here.maxY + 0.5 : there.minY >= here.minY - 0.5
        let field = leafRegion(containingGlobal: head)?.region
        let first = field.map { here.minY <= caretRect(forGlobal: $0.globalStart).minY + 0.5 } ?? false
        let last = field.map { here.maxY >= $0.canvasOrigin.y + $0.layout.boundingHeight - 1 } ?? false
        apply(editor?.moveVertically(down: down, place: target, firstLine: first, lastLine: last, atEdge: edge, extending: extending))
    }

    var lineStarts: [Int] {
        guard let (region, _) = leafRegion(containingGlobal: head) else { return [] }
        var starts: [Int] = []
        region.layout.flow.visitLines { line in
            starts.append(line.paragraphStart + line.range.location)
            return true
        }
        return starts
    }
}
