import Foundation
import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    public func insertEmoji(id: String, altText: String?) {
        let emoji = EmojiRef(id: id, instanceID: BlockID.generate().rawValue, altText: altText)
        apply(editor?.insertAtom(CharacterAttributes(emoji: emoji, spoiler: typing?.spoiler == true), replacing: nil))
    }
}
