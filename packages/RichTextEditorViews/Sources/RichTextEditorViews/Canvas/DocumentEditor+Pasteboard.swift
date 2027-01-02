import Foundation; import PlatformServices
import RichTextEditorCore

@available(macOS 12, *)
protocol TextPasteboard {
    var string: String? { get }
    var hasStrings: Bool { get }
    var richFragment: Data? { get }
    func write(_ string: String, richFragment: Data?)
}

public extension PlatformPasteboardType {
    static let richTextEditorFragment = PlatformPasteboardType("org.telegram.macos.richtexteditor.fragment")
}

@available(macOS 12, *)
struct PlatformPasteboardAdapter: TextPasteboard {
    var string: String? { Platform.current.pasteboard.string(forType: .string) }
    var richFragment: Data? { Platform.current.pasteboard.data(forType: .richTextEditorFragment) }
    var hasStrings: Bool { Platform.current.pasteboard.hasString }
    func write(_ string: String, richFragment: Data?) {
        Platform.current.pasteboard.write([(.string, Data(string.utf8))] + (richFragment.map { [(.richTextEditorFragment, $0)] } ?? []))
    }
}

@available(macOS 12, *)
extension DocumentEditor {
    func placeCaretForContextClick(at point: NSPoint) {
        guard !hasSelection else { return }
        let pos = closestGlobalPosition(to: point)
        if formulaLatex(atGlobal: pos) != nil { setCaret(global: pos + 1); return }
        if pos > 0, formulaLatex(atGlobal: pos - 1) != nil { setCaret(global: pos); return }
        if activeTable(at: pos) != nil { setCaret(global: pos); return }
        guard let code = boxes.first(where: { if case .code = $0.content { return $0.frame.contains(point) }; return false }) else { return }
        let regions = root.regions([code])
        guard let body = regions.last else { return }
        let inCode = regions.contains { pos >= $0.globalStart && pos <= $0.globalStart + $0.length }
        setCaret(global: inCode ? pos : min(max(pos, body.globalStart), body.globalStart + body.length))
    }

    public func cut() {
        copySelectionToPasteboard()
        apply(editor?.cut(allowingMedia: false))
    }

    public func copySelectionToPasteboard() {
        guard let clip = copiedSelection() else { return }
        let data = clip.blocks.isEmpty ? nil : try? DocumentCodec.encode(Document(blocks: clip.blocks))
        pasteboard.write(clip.text, richFragment: data)
    }

    public func pasteFromPasteboard() {
        (withPasteContext ?? { $0() })(insertContentFromPasteboard)
    }

    private func insertContentFromPasteboard() {
        let copied = pasteboard.richFragment.flatMap { try? DocumentCodec.decode($0).blocks } ?? []
        if !copied.isEmpty { return paste(copied.map(CanvasModelBlock.core)) }
        if let packet = hostPasteFragmentProvider?(), let blocks = RustBlockEditor.document(packet), !blocks.isEmpty {
            return paste(blocks)
        }
        guard let raw = pasteboard.string else { hostPasteFallback?(); return }
        apply(editor?.pasteText(raw))
    }
}
