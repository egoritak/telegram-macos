import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    public func indent() { apply(editor?.indent()) }
    public func outdent() { apply(editor?.outdent()) }
}
