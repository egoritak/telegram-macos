import Foundation

@available(macOS 12, *)
extension DocumentEditor {
    func selectWord(at pos: Int) { apply(editor?.selectWord(at: pos)) }
    func selectParagraph(at pos: Int) { apply(editor?.selectParagraph(at: pos)) }
    func selectAllText() { apply(editor?.selectAll()) }
}
