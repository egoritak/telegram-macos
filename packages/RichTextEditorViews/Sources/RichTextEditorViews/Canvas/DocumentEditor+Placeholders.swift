import Foundation; import LoomApp; import LoomTelegram
import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    private struct PlaceholderFacts: LoomEncodableRecord {
        let kind: String
        var style: String?
        let length: Int
        var list: String?
        var alignment: String?
        var firstLineIndent: Double?
        var start: Int?
        let x: CGFloat
        let y: CGFloat
        let insetY: CGFloat
        var mediaHeight: CGFloat?
        var gap: CGFloat?
    }

    struct PlaceholderDraw: LoomArgument {
        let text: String
        let origin: CGPoint
        let style: ParagraphStyleName

        init?(loomArgument value: Value) {
            guard case let .record(fields) = value, let style = fields["font"]?.asString.flatMap(ParagraphStyleName.init(rawValue:)),
                  let key = fields["key"]?.asString, let fallback = fields["fallback"]?.asString,
                  let x = fields["x"]?.asFiniteDouble, let y = fields["y"]?.asFiniteDouble else { return nil }
            self.style = style
            text = RichTextEditorView.localize(key, fallback)
            origin = CGPoint(x: x, y: y)
        }
    }

    func placeholderDraws(in dirtyRect: NSRect? = nil, forAccessibility: Bool = false) -> [PlaceholderDraw] {
        let visible = dirtyRect.flatMap { editor?.visibleBlocks(top: $0.minY, bottom: $0.maxY) } ?? order.indices
        let ids = Set(order[visible])
        let facts = boxes.compactMap { box -> PlaceholderFacts? in
            guard ids.contains(box.id), let text = root.fields[.init(id: box.id, field: .text)] else { return nil }
            switch box.content {
            case .paragraph(let inset, _, _):
                return .init(kind: "paragraph", style: text.style.rawValue, length: text.layout.length,
                             list: text.list?.marker.rawValue, alignment: text.paragraph.alignment.rawValue,
                             firstLineIndent: text.paragraph.firstLineIndent, start: box.start, x: box.frame.minX, y: box.frame.minY, insetY: inset)
            case .media(let area, let caption, _):
                return .init(kind: "caption", length: text.layout.length, x: box.frame.minX, y: box.frame.minY,
                             insetY: area.minY, mediaHeight: area.height, gap: caption.y - area.maxY)
            default: return nil
            }
        }
        return RichEditorLoom.evaluate("rich.editor.placeholder", "plan", [facts, anchor, head, forAccessibility], output: "draws") ?? []
    }
}
