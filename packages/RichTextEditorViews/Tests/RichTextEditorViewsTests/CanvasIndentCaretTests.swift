import XCTest
@testable import RichTextEditorViews
import RichTextEditorCore

@available(macOS 12, *)
final class CanvasIndentCaretTests: AppKitTestCase {
    func test_indentTwiceOnEmptyLine_caretSitsAtIndent() {
        let (v, _) = host([ParagraphBlock(id: BlockID("a"), runs: [])])
        v.setCaret(global: v.boxes[0].start)
        let before = v.caretRect(forGlobal: v.head)
        v.indent()
        v.indent()
        let after = v.caretRect(forGlobal: v.head)
        XCTAssertEqual(after.minX, before.minX + 48, accuracy: 0.5,
                       "two indents move the empty-line caret right by 2×24pt")
    }

    func test_indentTwiceOnEmptyQuoteChild_caretSitsAtIndentInsideQuote() {
        let v = makeCanvas([.blockQuote(BlockQuote(id: BlockID("q"), children: [
            .paragraph(ParagraphBlock(id: BlockID("a"), runs: []))
        ]))], width: 400, host: true)
        guard case .quote = v.boxes[0].content, let child = region(v, .paragraph(BlockID("a"))) else {
            return XCTFail("expected a block quote hosting one paragraph")
        }
        v.setCaret(global: child.globalStart)
        let before = v.caretRect(forGlobal: v.head)
        v.indent()
        v.indent()
        let after = v.caretRect(forGlobal: v.head)
        XCTAssertEqual(before.minX, child.canvasOrigin.x, accuracy: 0.5,
                       "the empty quote-child caret starts at the quote's text inset, not the canvas edge")
        XCTAssertEqual(after.minX, before.minX + 48, accuracy: 0.5,
                       "two indents move the empty quote-child caret right by 2×24pt")
    }

}
