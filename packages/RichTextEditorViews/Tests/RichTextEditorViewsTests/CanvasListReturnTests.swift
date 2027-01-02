import Foundation
import XCTest
@testable import RichTextEditorViews
import RichTextEditorCore

@available(macOS 12, *)
final class CanvasListReturnTests: AppKitTestCase {
    private func enterAfter(_ text: String, style: ParagraphStyleName = .body, marker: ListMarker? = nil,
                            level: Int = 0, shift: Bool = false) -> DocumentCanvasSession {
        let list = marker.map { ListMembership(marker: $0, level: level) }
        let (canvas, window) = host(blocks: [para("a", text, style: style, list: list)])
        canvas.setCaret(global: canvas.boxes[0].start + text.utf16.count)
        pressReturn(canvas, shift: shift, in: window)
        return canvas
    }

    func test_enterInListItem_addsNewListItem() {
        let v = enterAfter("One", marker: .ordered)
        let boxes = v.currentParagraphs()
        XCTAssertEqual(boxes.count, 2, "Enter splits the item into two list paragraphs")
        XCTAssertEqual(boxes[1].list?.marker, .ordered, "the new paragraph continues the list")
        XCTAssertEqual(v.head, v.boxes[1].start, "caret lands in the new item")
    }

    func test_shiftEnterInListItem_startsFreshBodyParagraph() {
        let v = enterAfter("One", marker: .bullet, shift: true)
        let boxes = v.currentParagraphs()
        XCTAssertEqual(boxes.count, 2, "Shift+Enter splits off a new paragraph")
        XCTAssertEqual(boxes[0].list?.marker, .bullet, "the original item stays a bullet")
        XCTAssertNil(boxes[1].list, "the new paragraph breaks out of the list")
        XCTAssertEqual(boxes[1].style, .body, "the new paragraph is a plain body paragraph")
        XCTAssertEqual(v.head, v.boxes[1].start, "caret lands in the new paragraph")
        XCTAssertEqual(v.placeholderDraws().count, 1, "the new empty body paragraph shows 'Type something…'")
    }

    func test_shiftEnterInHeading_startsFreshBodyParagraph() {
        let v = enterAfter("Title", style: .heading1, shift: true)
        let boxes = v.currentParagraphs()
        XCTAssertEqual(boxes.count, 2)
        XCTAssertEqual(boxes[0].style, .heading1, "the heading stays a heading")
        XCTAssertEqual(boxes[1].style, .body, "Shift+Enter breaks out of the heading into a body paragraph")
    }

    func test_enterOnEmptyTopLevelItem_leavesTheList() {
        let v = enterAfter("", marker: .ordered)
        XCTAssertEqual(v.currentParagraphs().count, 1, "no new item is created")
        XCTAssertNil(v.currentParagraphs()[0].list, "Enter on an empty top-level item leaves the list")
    }

    func test_enterOnEmptyNestedItem_outdentsOneLevel() {
        let v = enterAfter("", marker: .bullet, level: 2)
        XCTAssertEqual(v.currentParagraphs().count, 1)
        XCTAssertEqual(v.currentParagraphs()[0].list?.level, 1, "Enter on an empty nested item outdents one level")
    }

    func test_emptyListItemCaret_sitsAtTextIndent_notInMarkerGutter() {
        let list = ListMembership(marker: .ordered, level: 0)
        let (v, _) = host(blocks: [para("a", list: list)])
        v.setCaret(global: v.boxes[0].start)
        let region = region(v, .paragraph(BlockID("a")))!
        let indent = AttributedStringMapper().styleSheet.paragraphStyle(for: .body, attributes: .default, list: list).firstIndent
        let caret = v.caretRect(forGlobal: v.head)
        XCTAssertGreaterThan(indent, 1, "an ordered list item is indented")
        XCTAssertEqual(caret.minX, region.canvasOrigin.x + indent, accuracy: 0.5,
                       "an empty list item's caret sits at the text indent, after the marker — not at x = 0")
    }

    func test_emptyListItem_showsNoBodyPlaceholder() {
        let (v, _) = host(blocks: [para("a", list: ListMembership(marker: .bullet, level: 0))])
        XCTAssertTrue(v.placeholderDraws().isEmpty, "an empty list item shows its marker, not the 'Type something…' placeholder")
    }

    func test_emptyBodyParagraph_keepsPlaceholder() {
        let (v, _) = host(blocks: [para("a")])
        v.setCaret(global: v.boxes[0].start)
        XCTAssertEqual(v.placeholderDraws().count, 1, "the caret's empty plain paragraph shows its placeholder")
    }

    func test_enterInList_newEmptyItemHasNoPlaceholderOverMarker() {
        let v = enterAfter("qwef", marker: .bullet)
        XCTAssertEqual(v.currentParagraphs().count, 2)
        XCTAssertTrue(v.placeholderDraws().isEmpty, "the new empty bullet shows no placeholder overlapping its marker")
    }

    func test_enterInPlainParagraph_staysSoftBreak() {
        let v = enterAfter("One")
        XCTAssertEqual(v.currentParagraphs().count, 1, "Enter in a plain paragraph stays in the block (soft break, unchanged)")
    }
}
