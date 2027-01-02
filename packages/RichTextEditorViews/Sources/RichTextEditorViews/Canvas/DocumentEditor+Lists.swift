import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    func toggleChecklist(_ id: BlockID) { apply(editor?.toggleChecklist(id)) }
    public func setList(_ marker: ListMarker?) { apply(editor?.setList(marker)) }
}
