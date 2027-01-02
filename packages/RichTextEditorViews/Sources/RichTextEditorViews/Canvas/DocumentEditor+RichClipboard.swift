import Foundation
import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    func copiedSelection() -> (text: String, blocks: [Block])? {
        guard let clip = editor?.copy(allowingMedia: false) else { return nil }
        return (clip.text, clip.blocks.compactMap { if case .core(let block) = $0 { return block }; return nil })
    }

    public func selectedFragment() -> [Block] { copiedSelection()?.blocks ?? [] }

    public func insertFragment(_ fragment: [Block], downgradeUnsupportedActions: Bool = false) {
        let blocks = downgradeUnsupportedActions ? Document(blocks: fragment).convertingUnsupportedButtonActions().blocks : fragment
        apply(editor?.paste(blocks.map(CanvasModelBlock.core), presentMedia: []))
    }
}
