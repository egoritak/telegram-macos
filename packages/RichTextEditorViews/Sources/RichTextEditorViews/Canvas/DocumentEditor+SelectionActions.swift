import Foundation

@available(macOS 12, *)
extension DocumentEditor {
    func selectWord(at pos: Int) {
        guard let (from, to) = tokenizer.wordRange(atGlobal: pos) else { return }
        setSelection(from: from, to: to)
    }

    func selectParagraph(at pos: Int) {
        guard let (from, to) = tokenizer.paragraphRange(atGlobal: pos) else { return }
        setSelection(from: from, to: to)
    }

    func selectAllText() {
        setSelection(from: boxes.first?.nodeStart ?? firstRenderableGlobal(), to: lastRenderableGlobal())
    }
}
