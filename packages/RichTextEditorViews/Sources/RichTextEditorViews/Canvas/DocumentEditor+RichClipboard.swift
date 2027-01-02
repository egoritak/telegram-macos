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
        paste(fragment.map(CanvasModelBlock.core), downgradeUnsupportedActions: downgradeUnsupportedActions)
    }

    func paste(_ blocks: [CanvasModelBlock], downgradeUnsupportedActions: Bool = true) {
        guard !blocks.isEmpty else { return }
        func imported(_ block: Block) -> Block? {
            Document(blocks: [block]).convertingUnsupportedButtonActions().blocks.first
        }
        func caption(_ id: BlockID, _ runs: [TextRun]) -> [TextRun] {
            guard runs.contains(where: { $0.attributes.button != nil }) else { return runs }
            guard case .paragraph(let paragraph)? = imported(.paragraph(ParagraphBlock(id: id, runs: runs))) else { return [] }
            return paragraph.runs
        }
        let fragment: [CanvasModelBlock] = !downgradeUnsupportedActions ? blocks : blocks.compactMap { block in
            switch block {
            case .core(let content): return imported(content).map(CanvasModelBlock.core)
            case .media(var media):
                media.caption = caption(media.id, media.caption)
                return .media(media)
            case .mediaGroup(var group):
                group.caption = caption(group.id, group.caption)
                return .mediaGroup(group)
            }
        }
        apply(editor?.paste(fragment, presentMedia: []))
    }
}
