import Foundation
import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    func toggleCollapsed(box id: BlockID) { apply(editor?.toggleCollapsed(id)) }
}
