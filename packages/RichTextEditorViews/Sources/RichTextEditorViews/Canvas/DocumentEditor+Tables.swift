import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    func activeTable(at position: Int? = nil) -> (box: TableBlock, row: Int, col: Int)? {
        guard !root.tables.isEmpty, case .paragraph(let id) = leafRegion(containingGlobal: position ?? head)?.region.ref else { return nil }
        for table in root.tables.values {
            for (row, data) in table.block.rows.enumerated() {
                if let column = data.cells.firstIndex(where: { cell in cell.blocks.contains { $0.id == id } }) {
                    return (table.block, row, column)
                }
            }
        }
        return nil
    }

    public func toggleTableBordered() { apply(editor?.toggleTableBordered()) }
    public func toggleTableCompact() { apply(editor?.toggleTableCompact()) }
    public func insertTableRowAbove() { apply(editor?.insertRow(above: true)) }
    public func insertTableRowBelow() { apply(editor?.insertRow(above: false)) }
    public func insertTableColumnLeft() { apply(editor?.insertColumn(left: true)) }
    public func insertTableColumnRight() { apply(editor?.insertColumn(left: false)) }
    public func deleteTableRow() { apply(editor?.deleteRows()) }
    public func deleteTableColumn() { apply(editor?.deleteColumns()) }
    public func setTableColumnAlignment(_ alignment: TextAlignment) { apply(editor?.setColumnAlignment(alignment)) }
    func setTableCellBackground(_ color: RGBAColor?) { apply(editor?.setCellBackground(color)) }
    public func insertTable(rows: Int, columns: Int) { apply(editor?.insertTable(rows: rows, columns: columns)) }
}
