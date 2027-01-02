import XCTest
import Foundation
@testable import RichTextEditorViews
import PlatformServices
import RichTextEditorCore

@available(macOS 12, *)
final class GapCursorTests: AppKitTestCase {
    private func canvas() -> DocumentCanvasSession {
        makeCanvas([
            .core(para("a", "Above")), .media(MediaBlock(id: BlockID("img"), kind: .image, mediaID: "x", caption: [TextRun(text: "Cap")]))
        ], width: 300, height: 300)
    }

    func testCustomEmojiAtMediaGapCreatesParagraphBeforeTheCaptionedMedia() throws {
        let view = canvas()
        try checkInsertion(view, position: view.boxes[1].start, paragraphIndex: 1)
    }

    func testCustomEmojiAtButtonCreatesParagraphAfterTheRow() throws {
        let view = makeCanvas([.buttonRow(ButtonRowBlock(id: BlockID("buttons")))], width: 300)
        try checkInsertion(view, position: view.boxes[0].start + 1, paragraphIndex: 1)
    }

    func testFormulaAtMediaGapCreatesParagraphBeforeTheCaptionedMedia() throws {
        let view = canvas()
        try checkInsertion(view, position: view.boxes[1].start, paragraphIndex: 1, formula: "a+b")
    }

    func testFormulaAtButtonBoundaryCreatesParagraphAfterTheRow() throws {
        let view = makeCanvas([.buttonRow(ButtonRowBlock(id: BlockID("buttons")))], width: 300)
        try checkInsertion(view, position: view.boxes[0].start, paragraphIndex: 1, formula: "a+b")
    }

    private func checkInsertion(_ view: DocumentCanvasSession, position: Int, paragraphIndex: Int, formula: String? = nil) throws {
        let original = view.currentModelBlocks()
        view.setCaret(global: position)
        if let formula {
            view.insertFormula(latex: formula)
        } else {
            view.insertEmoji(id: "123", altText: "👋")
        }
        var result = view.currentModelBlocks()
        XCTAssertEqual(result.count, original.count + 1)
        guard result.count == original.count + 1 else { return }
        let inserted = result.remove(at: paragraphIndex)
        XCTAssertEqual(result, original)
        guard case .core(.paragraph(let paragraph)) = inserted else { return XCTFail() }
        let runs = paragraph.runs
        XCTAssertEqual(runs.count, 1)
        XCTAssertEqual(runs.first?.text, "\u{FFFC}")
        if let formula {
            XCTAssertEqual(runs.first?.attributes.formula, formula)
        } else {
            XCTAssertEqual(runs.first?.attributes.emoji?.id, "123")
            XCTAssertEqual(runs.first?.attributes.emoji?.altText, "👋")
        }
        XCTAssertEqual(view.view.selectedRange(), NSRange(location: view.boxes[paragraphIndex].start + 1, length: 0))
        XCTAssertTrue(view.performCommand("undo:"))
        XCTAssertEqual(view.currentModelBlocks(), original)
        XCTAssertEqual(view.view.selectedRange(), NSRange(location: position, length: 0))
    }

    func test_gapPositionIsImageNodeStart_andHasNoTextBox() {
        let v = canvas()
        let img = v.boxes[1]
        XCTAssertNil(v.leafRegion(containingGlobal: img.start))
        XCTAssertEqual(v.caretRect(forGlobal: img.start).height, v.mediaArea(img.id).height)
    }

    func test_tapOnImageArea_landsOnGap() throws {
        let v = canvas()
        let img = try XCTUnwrap(v.boxes.first { $0.id == BlockID("img") })
        let rect = v.mediaArea(img.id)
        let p = CGPoint(x: rect.midX, y: rect.midY)
        XCTAssertEqual(v.closestGlobalPosition(to: p), img.start)
    }
}
