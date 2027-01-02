import Foundation
import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    func performDeleteBackward() { apply(editor?.performDeleteBackward()) }
    func performDeleteForward() { apply(editor?.performDeleteForward()) }
    func insertReturn(leavingBlock: Bool) { apply(editor?.insertReturn(leavingBlock: leavingBlock)) }

    func insertNewline() {
        if onReturnKey?() != true { apply(editor?.insertNewline()) }
    }
}
