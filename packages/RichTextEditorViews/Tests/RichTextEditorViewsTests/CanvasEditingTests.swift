import XCTest
import Foundation
@testable import RichTextEditorViews
import PlatformServices
import RichTextEditorCore

@available(macOS 12, *)
final class CanvasEditingTests: AppKitTestCase {
    func testTypingAtParagraphEdgesBetweenButtonRowsKeepsFormattingAndUndo() throws {
        for offset in [0, 1, 3] {
            let view = makeCanvas([
                .buttonRow(ButtonRowBlock(id: BlockID("before"))),
                .paragraph(ParagraphBlock(id: BlockID("body"), runs: [TextRun(text: "A😀")])),
                .buttonRow(ButtonRowBlock(id: BlockID("after")))
            ], width: 300)
            let original = view.currentModelBlocks()
            let start = view.boxes[1].start + offset
            view.setCaret(global: start)
            view.toggleBold()
            view.view.insertText("é", replacementRange: NSRange(location: NSNotFound, length: 0))

            let paragraph = try XCTUnwrap(view.currentParagraphs().last)
            XCTAssertEqual(paragraph.text, ("A😀" as NSString).replacingCharacters(in: NSRange(location: offset, length: 0), with: "é"))
            XCTAssertEqual(paragraph.runs.first { $0.text == "é" }?.attributes.bold, true)
            XCTAssertEqual(view.view.selectedRange(), NSRange(location: start + 1, length: 0))
            XCTAssertEqual(view.currentModelBlocks().first, original.first)
            XCTAssertEqual(view.currentModelBlocks().last, original.last)
            XCTAssertTrue(view.performCommand("undo:"))
            XCTAssertEqual(view.currentModelBlocks(), original)
            XCTAssertEqual(view.view.selectedRange(), NSRange(location: start, length: 0))
        }
    }

    func testTypingAndDeletingRunsUndoToTheirOwnTextAndCaret() {
        let view = canvas(["Alpha", "Beta"])
        view.moveCaretToEnd()
        let start = view.head
        let original = view.currentModelBlocks()

        view.commitText("a")
        view.commitText("b")
        view.commitText("c")
        let typed = view.currentModelBlocks()
        XCTAssertEqual(view.head, start + 3)
        view.performDeleteBackward()
        view.performDeleteBackward()
        let deleted = view.currentModelBlocks()
        XCTAssertEqual(view.head, start + 1)

        XCTAssertTrue(view.performCommand("undo:"))
        XCTAssertEqual(view.currentModelBlocks(), typed)
        XCTAssertEqual(view.view.selectedRange(), NSRange(location: start + 3, length: 0))
        XCTAssertTrue(view.performCommand("undo:"))
        XCTAssertEqual(view.currentModelBlocks(), original)
        XCTAssertEqual(view.view.selectedRange(), NSRange(location: start, length: 0))
        XCTAssertEqual(view.allowsCommand(named: "undo:"), false)
        XCTAssertTrue(view.performCommand("redo:"))
        XCTAssertEqual(view.currentModelBlocks(), typed)
        XCTAssertTrue(view.performCommand("redo:"))
        XCTAssertEqual(view.currentModelBlocks(), deleted)
        XCTAssertEqual(view.view.selectedRange(), NSRange(location: start + 1, length: 0))
    }

    func testReplacingDraftWithSameBlockIDClearsHistoryAndComposition() {
        let view = makeCanvas([para("draft", "First")])
        view.moveCaretToEnd()
        view.commitText("!")
        view.mark("ni", selecting: NSRange(location: 2, length: 0), replacing: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(view.hasMarkedText())
        XCTAssertEqual(view.allowsCommand(named: "undo:"), true)
        view.setBlocks([para("draft", "ثان")], width: 320)
        XCTAssertFalse(view.hasMarkedText())
        XCTAssertEqual(view.allowsCommand(named: "undo:"), false)
        XCTAssertEqual(view.allowsCommand(named: "redo:"), false)
        view.moveCaretToEnd()
        view.commitText("字")
        XCTAssertEqual(view.text(inGlobalRange: 0, view.documentSize), "ثان字")
        XCTAssertTrue(view.performCommand("undo:"))
        XCTAssertEqual(view.text(inGlobalRange: 0, view.documentSize), "ثان")
        XCTAssertEqual(view.allowsCommand(named: "undo:"), false)
    }

    func testRejectedOpeningLeavesNoPreviousDraftOrHistory() {
        let view = makeCanvas([para("draft", "First")])
        let nested = (0..<65).reduce(para("p", "New")) { block, i in
            Block.blockQuote(BlockQuote(id: BlockID("q\(i)"), children: [block]))
        }
        for invalid in [false, true] {
            view.setBlocks([para("draft", "Private")], width: 320)
            view.commitText("!")
            view.mark("ni", selecting: NSRange(location: 2, length: 0), replacing: NSRange(location: NSNotFound, length: 0))
            XCTAssertTrue(view.hasOpenDocument && view.hasMarkedText())
            if invalid { view.load(RustBlockEditor(opening: [2, 0]), width: 320) }
            else { view.setBlocks([nested], width: 320) }
            XCTAssertFalse(view.hasOpenDocument || view.hasMarkedText())
            XCTAssertTrue(view.boxes.isEmpty && view.allLeafRegions().isEmpty)
            XCTAssertEqual(view.allowsCommand(named: "undo:"), false)
            XCTAssertTrue(view.outgoingBlocks().isEmpty)
        }
    }
}
