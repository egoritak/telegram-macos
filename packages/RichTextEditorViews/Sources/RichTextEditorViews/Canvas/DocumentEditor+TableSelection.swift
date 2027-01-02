import Colors; import Foundation; import LoomApp; import LoomTelegram; import PlatformServices
import RichTextEditorCore

@available(macOS 12, *)
struct TableStructuralSelection: Equatable {
    let isColumn: Bool
    var range: ClosedRange<Int>

    static func rows(_ range: ClosedRange<Int>) -> Self { Self(isColumn: false, range: range) }
    static func columns(_ range: ClosedRange<Int>) -> Self { Self(isColumn: true, range: range) }
}

@available(macOS 12, *)
enum TableRangeEnd: String { case lower, upper }

@available(macOS 12, *)
private struct TableMenuFacts: LoomEncodableRecord {
    let kind = "table"
    let column: Bool
    let lower: Int
    let upper: Int
    let rows: Int
    let columns: Int
    let headers: [Int]
    let bordered: Bool
    let compact: Bool
}

@available(macOS 12, *)
extension DocumentEditor {
    func geometricTableHandleHit(at point: CGPoint) -> (box: TableBlock, kind: TableStructuralSelection)? {
        guard let hit = editor?.tableHandle(at: point) ?? nil, order.indices.contains(hit.block),
              let table = root.tables[order[hit.block]] else { return nil }
        return (table.block, TableStructuralSelection(isColumn: hit.isColumn, range: hit.index...hit.index))
    }

    func selectTable(_ clicked: TableStructuralSelection, in box: TableBlock? = nil, extending: Bool = false) {
        guard let table = box ?? activeTable()?.box else { return }
        var selection = clicked
        if extending, let current = tableSelection, current.table == table.id, current.kind.isColumn == clicked.isColumn {
            let existing = current.kind.range, added = clicked.range
            selection.range = min(existing.lowerBound, added.lowerBound)...max(existing.upperBound, added.upperBound)
        }
        apply(editor?.selectTable(table.id, selection))
    }

    func clearTableSelection() {
        if tableSelection != nil { apply(editor?.clearBlockSelection()) }
    }

    func structuralRowRange() -> ClosedRange<Int>? { tableSelection?.kind.isColumn == false ? tableSelection?.kind.range : nil }
    func structuralColumnRange() -> ClosedRange<Int>? { tableSelection?.kind.isColumn == true ? tableSelection?.kind.range : nil }

    func tableMenuFacts() -> Value? {
        guard let selection = tableSelection, let active = activeTable(), active.box.id == selection.table else { return nil }
        let range = selection.kind.range, table = active.box
        return TableMenuFacts(column: selection.kind.isColumn, lower: range.lowerBound, upper: range.upperBound,
                              rows: table.rowCount, columns: table.columnCount, headers: table.rows.indices.filter { table.rows[$0].isHeader },
                              bordered: table.bordered, compact: table.compact).loomValue
    }

    func performTableMenuAction(_ id: String) {
        switch id {
        case "addColumnLeft": apply(editor?.tableMenu(.addColumnLeft))
        case "addColumnRight": apply(editor?.tableMenu(.addColumnRight))
        case "deleteColumns": apply(editor?.tableMenu(.deleteColumns))
        case "alignLeft": apply(editor?.tableMenu(align: .left))
        case "alignCenter": apply(editor?.tableMenu(align: .center))
        case "alignRight": apply(editor?.tableMenu(align: .right))
        case "addRowAbove": apply(editor?.tableMenu(.addRowAbove))
        case "addRowBelow": apply(editor?.tableMenu(.addRowBelow))
        case "deleteRows": apply(editor?.tableMenu(.deleteRows))
        case "borders": apply(editor?.tableMenu(.toggleBordered))
        case "compact": apply(editor?.tableMenu(.toggleCompact))
        default: return
        }
    }

    func extendTableSelection(end: TableRangeEnd, toward point: CGPoint) {
        guard let sel = tableSelection, let box = boxes.first(where: { $0.id == sel.table }),
              case let .table(border, scroll, columns, heights) = box.content else { return }
        var range = sel.kind.range
        let isColumn = sel.kind.isColumn
        let index: Int
        if isColumn {
            let x = point.x - box.frame.minX + scroll
            index = columns.lastIndex { $0.left <= x } ?? 0
        } else {
            var top = box.frame.minY + border
            index = heights.prefix { height in
                top += height + border
                return top <= point.y
            }.count
        }
        let lastIndex = (isColumn ? columns.count : heights.count) - 1
        switch end {
        case .lower:
            range = min(max(index, 0), range.upperBound)...range.upperBound
        case .upper:
            range = range.lowerBound...max(min(index, lastIndex), range.lowerBound)
        }
        apply(editor?.selectTable(sel.table, TableStructuralSelection(isColumn: isColumn, range: range)))
    }
}
