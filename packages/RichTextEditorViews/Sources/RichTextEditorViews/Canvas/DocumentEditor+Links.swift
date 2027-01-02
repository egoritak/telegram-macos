import Foundation

@available(macOS 12, *)
extension DocumentEditor {
    func setLink(_ url: String?) {
        guard var targets = editor?.selectionTargets(), !targets.isEmpty else { return }
        for index in targets.indices { targets[index].attributes.link = url }
        apply(editor?.restyle(targets))
    }

    func removeLink() { setLink(nil) }

    public func selectedText() -> String { text(inGlobalRange: selFrom, selTo) }

    public func applyLink(text rawText: String, url: String?) {
        let text = rawText.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        if !text.isEmpty, text == selectedText() { return setLink(url) }
        if !hasSelection { breakUndoCoalescing() }
        if !text.isEmpty, var typing {
            typing.link = url
            apply(editor?.type(as: typing), reporting: false)
        }
        commitText(text)
        selectedGlobalRange = (head - text.utf16.count, head)
    }

    public func currentLink() -> String? {
        guard let targets = editor?.selectionTargets(), let url = targets.first?.attributes.link,
              targets.allSatisfy({ $0.attributes.link == url }) else { return nil }
        return url
    }
}
