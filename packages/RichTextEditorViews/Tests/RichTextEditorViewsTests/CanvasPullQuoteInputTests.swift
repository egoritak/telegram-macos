import Foundation
import LoomCore
import XCTest
@testable import RichTextEditorViews
import RichTextEditorCore

@available(macOS 12, *)
final class CanvasPullQuoteInputTests: AppKitTestCase {
    private func canvas(body: String = "Quote", author: String = "", underlineAuthor: Bool = false, host: Bool = false) -> (DocumentCanvasSession, LeafTextRegion) {
        let aAttrs = underlineAuthor ? CharacterAttributes(underline: true) : CharacterAttributes()
        let q = PullQuote(id: BlockID("q"),
                          runs: body.isEmpty ? [] : [TextRun(text: body)],
                          author: author.isEmpty ? [] : [TextRun(text: author, attributes: aAttrs)])
        let c = makeCanvas([.pullQuote(q)], width: 400, host: host)
        return (c, region(c, .pullQuote(q.id))!)
    }

    private func currentQuote(_ c: DocumentCanvasSession) throws -> PullQuote {
        try XCTUnwrap(c.currentBlocks().compactMap { if case let .pullQuote(q) = $0 { return q }; return nil }.first)
    }

    func test_emptyPullQuote_caretStyleAndBackspace() throws {
        let v = makeCanvas([para("a")], width: 400, host: true)
        v.setCaret(global: v.boxes[0].start)
        v.makePullQuote()
        v.layoutSubtreeIfNeeded()
        let pq = try XCTUnwrap(region(v, .pullQuote(v.boxes[0].id)))
        XCTAssertEqual(v.caretRect(forGlobal: v.head).minX, v.boxes[0].frame.midX, accuracy: 1)
        XCTAssertNil(region(v, .quoteAuthor(v.boxes[0].id)))
        XCTAssertEqual(v.boxes[0].size, pq.length + 2)

        v.view.insertText("q", replacementRange: NSRange(location: NSNotFound, length: 0))
        let attrs = pq.layout.attributedString.attributes(at: 0, effectiveRange: nil)
        XCTAssertEqual(pq.layout.attributedString.string, "q")
        XCTAssertTrue(LoomFont.attribute(attrs[.font])?.isItalic == true)
        XCTAssertEqual(shownParagraph(attrs[.paragraphStyle], v.mapper.styleSheet.paragraphStyle(for: .pullQuote, attributes: .default))?.alignment, .center)

        let v2 = makeCanvas([para("a")], width: 400, host: true)
        v2.setCaret(global: v2.boxes[0].start)
        v2.makePullQuote()
        v2.performDeleteBackward()
        XCTAssertEqual(v2.boxes.count, 1)
        let p = try XCTUnwrap(v2.currentParagraphs().first)
        XCTAssertEqual(p.text.utf16.count, 0)
        XCTAssertEqual(p.style, .body)
    }

    func test_authorRenderingRegionsHitTestTypingAndBackspace() throws {
        let (v, pq) = canvas(body: "Few understood", author: "Ada", host: true)
        let a = try XCTUnwrap(currentQuote(v).author.first)
        XCTAssertEqual(a.text, "Ada")
        XCTAssertFalse(a.attributes.bold || a.attributes.italic || a.attributes.foreground != nil)

        let author = try XCTUnwrap(region(v, .quoteAuthor(BlockID("q"))))
        let attrs = author.layout.attributedString.attributes(at: 0, effectiveRange: nil)
        let font = LoomFont.attribute(attrs[.font])
        XCTAssertTrue(font?.isBold == true)
        XCTAssertTrue(font?.isItalic == true)
        XCTAssertEqual(shownParagraph(attrs[.paragraphStyle], v.mapper.styleSheet.paragraphStyle(for: .caption, attributes: ParagraphAttributes(alignment: .center)))?.alignment, .center)

        let authorRegions = v.allLeafRegions().filter { if case .quoteAuthor = $0.ref { return true }; return false }
        XCTAssertEqual(authorRegions.count, 1)
        XCTAssertEqual(authorRegions.first?.globalStart, pq.globalStart + pq.length + 2)
        XCTAssertEqual(authorRegions.first?.length, 3)
        XCTAssertEqual(v.boxes[0].size, pq.length + author.length + 4)

        let pos = v.closestGlobalPosition(to: CGPoint(x: author.canvasOrigin.x + 2, y: author.canvasOrigin.y + 2))
        XCTAssertGreaterThanOrEqual(pos, author.globalStart)
        XCTAssertEqual(v.leafRegion(containingGlobal: pos)?.region.ref, .quoteAuthor(BlockID("q")))

        v.setCaret(global: author.globalStart + 1)
        XCTAssertEqual(v.caretRect(forGlobal: v.head), author.layout.caretRect(atOffset: 1).offsetBy(dx: author.canvasOrigin.x, dy: author.canvasOrigin.y))

        v.setCaret(global: author.globalStart + 3)
        v.performDeleteBackward()
        XCTAssertEqual(author.layout.attributedString.string, "Ad")
        XCTAssertEqual(pq.layout.attributedString.string, "Few understood")
        v.setCaret(global: author.globalStart)
        v.performDeleteBackward()
        XCTAssertEqual(author.layout.attributedString.string, "Ad")

        let (vEmpty, pqEmpty) = canvas(body: "Quote", author: "", host: true)
        let emptyAuthor = try XCTUnwrap(region(vEmpty, .quoteAuthor(BlockID("q"))))
        vEmpty.setCaret(global: emptyAuthor.globalStart)
        let caret = vEmpty.caretRect(forGlobal: vEmpty.head)
        XCTAssertEqual(caret.minX, vEmpty.boxes[0].frame.midX, accuracy: 0.5)
        XCTAssertEqual(caret.minY, emptyAuthor.canvasOrigin.y, accuracy: 0.5)
        XCTAssertGreaterThan(caret.height, 0)
        XCTAssertEqual(vEmpty.leafRegion(containingGlobal: vEmpty.head)?.region.ref, .quoteAuthor(BlockID("q")))
        vEmpty.view.insertText("Ada", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(emptyAuthor.layout.attributedString.string, "Ada")
        XCTAssertEqual(pqEmpty.layout.attributedString.string, "Quote")
    }

    func test_typingAcrossTwoAuthorLinesReplacesSelectionAndUndoes() throws {
        let view = makeCanvas([
            .pullQuote(PullQuote(id: BlockID("q1"), runs: [TextRun(text: "First")], author: [TextRun(text: "Ada")])),
            para("p", "middle"),
            .pullQuote(PullQuote(id: BlockID("q2"), runs: [TextRun(text: "Second")], author: [TextRun(text: "Grace")]))
        ], width: 400)
        let first = try XCTUnwrap(region(view, .quoteAuthor(BlockID("q1"))))
        let last = try XCTUnwrap(region(view, .quoteAuthor(BlockID("q2"))))
        let start = first.globalStart + 1, end = last.globalStart + 2
        view.selectedGlobalRange = (end, start)
        let original = view.currentModelBlocks()
        view.view.insertText("😀", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(region(view, .pullQuote(BlockID("q1")))?.layout.attributedString.string, "First")
        XCTAssertEqual(region(view, first.ref)?.layout.attributedString.string, "A😀")
        XCTAssertEqual(region(view, .paragraph(BlockID("p")))?.length, 0)
        XCTAssertEqual(region(view, .pullQuote(BlockID("q2")))?.layout.attributedString.string, "")
        XCTAssertEqual(region(view, last.ref)?.layout.attributedString.string, "ace")
        XCTAssertEqual(view.view.selectedRange(), NSMakeRange(start + 2, 0))
        XCTAssertTrue(view.performCommand("undo:"))
        XCTAssertEqual(view.currentModelBlocks(), original)
        XCTAssertEqual(view.anchor, end)
        XCTAssertEqual(view.head, start)
    }

    private func assertExited(_ c: DocumentCanvasSession, _ quote: LeafTextRegion, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(region(c, quote.ref)?.layout.attributedString.string, "Quote", file: file, line: line)
        XCTAssertEqual(region(c, .quoteAuthor(BlockID("q")))?.layout.attributedString.string, "Ada", file: file, line: line)
        XCTAssertEqual(c.boxes.count, 2, file: file, line: line)
        XCTAssertTrue(c.currentParagraphs().last?.id == c.boxes.last?.id, file: file, line: line)
        XCTAssertEqual(c.head, c.boxes.last?.start, file: file, line: line)
    }

    func test_returnPathsInQuoteBodyAndSelectionAndDoubleReturn() throws {
        let triggers: [(DocumentCanvasSession) -> Void] = [
            { pressReturn($0, keyCode: 36) }, { pressReturn($0, keyCode: 76) },
            { $0.insertNewline() }, { XCTAssertTrue($0.performCommand("insertNewline:")) },
        ]
        for trigger in triggers {
            for (anchor, head, expected) in [(0, 0, "\nQuote"), (2, 2, "Qu\note"), (5, 5, "Quote\n"), (4, 1, "Q\ne")] {
                let (c, q) = canvas(author: "Ada")
                if anchor == head { c.setCaret(global: q.globalStart + head) }
                else { c.selectedGlobalRange = (q.globalStart + anchor, q.globalStart + head) }
                trigger(c)
                XCTAssertEqual(q.layout.attributedString.string, expected)
                XCTAssertEqual(region(c, .quoteAuthor(BlockID("q")))?.layout.attributedString.string, "Ada")
                XCTAssertEqual(c.head, q.globalStart + head + 1)
                XCTAssertEqual(c.anchor, c.head)
                XCTAssertEqual(c.boxes.count, 1)
            }
            let (c, q) = canvas(author: "Ada")
            c.setCaret(global: q.globalStart + q.length)
            trigger(c)
            trigger(c)
            assertExited(c, q)
        }
    }

    private func checkReturn(_ c: DocumentCanvasSession, viaSelector: Bool, check: () throws -> Void = {}) rethrows {
        let before = c.currentModelBlocks(), beforeHead = c.head
        if viaSelector { c.insertNewline() } else { pressReturn(c) }
        try check()
        let after = c.currentModelBlocks()
        XCTAssertTrue(c.performCommand("undo:"))
        XCTAssertEqual(c.currentModelBlocks(), before)
        XCTAssertEqual(c.head, beforeHead)
        XCTAssertTrue(c.performCommand("redo:"))
        XCTAssertEqual(c.currentModelBlocks(), after)
    }

    func test_returnAtQuoteEndMovesCaretAndUndoesAndRespectsHostHook() throws {
        let (c, q) = canvas(author: "Ada")
        c.setCaret(global: q.globalStart + q.length)
        let beforeCaret = c.caretRect(forGlobal: c.head)
        pressReturn(c); c.layoutSubtreeIfNeeded()
        let afterCaret = c.caretRect(forGlobal: c.head)
        XCTAssertGreaterThan(afterCaret.minY, beforeCaret.minY + 1)
        XCTAssertLessThan(afterCaret.minY, try XCTUnwrap(region(c, .quoteAuthor(BlockID("q")))).canvasOrigin.y)

        for viaSelector in [false, true] {
            let (c, q) = canvas(author: "Ada")
            c.setCaret(global: q.globalStart + q.length)
            try checkReturn(c, viaSelector: viaSelector)
            c.commitText("Next")
            XCTAssertEqual(c.allLeafRegions().first?.layout.attributedString.string, "Quote\nNext")
        }

        for consumed in [true, false] {
            let (c, q) = canvas(author: "Ada")
            c.setCaret(global: q.globalStart + 2)
            var count = 0
            c.onReturnKey = { count += 1; return consumed }
            c.insertNewline()
            XCTAssertEqual(count, 1)
            XCTAssertEqual(q.layout.attributedString.string, consumed ? "Quote" : "Qu\note")
        }
    }

    func test_authorOnlyQuoteReturnAndEmptyQuoteAndNestedAndResize() throws {
        for viaSelector in [false, true] {
            let (c, _) = canvas(body: "", author: "Ada Lovelace", underlineAuthor: true)
            c.setCaret(global: c.boxes[0].start)
            try checkReturn(c, viaSelector: viaSelector) {
                XCTAssertEqual(c.boxes.count, 2)
                XCTAssertEqual(c.allLeafRegions().first?.ref, .pullQuote(BlockID("q")))
                let p = try XCTUnwrap(c.currentParagraphs().last)
                XCTAssertEqual(p.style, .body)
                XCTAssertEqual(p.text.utf16.count, 0)
                XCTAssertEqual(c.head, c.boxes.last?.start)
            }

            let (empty, eq) = canvas(body: "", author: "")
            empty.setCaret(global: eq.globalStart)
            if viaSelector { empty.insertNewline() } else { pressReturn(empty) }
            XCTAssertEqual(empty.boxes.count, 1)
            XCTAssertEqual(empty.currentParagraphs().count, 1)
        }

        for (body, author, setup): (String, String, (DocumentCanvasSession) -> Void) in [
            ("\n", "Ada Lovelace", { $0.setCaret(global: $0.boxes[0].start + 1) }),
            ("Quote", "Ada Lovelace", { $0.selectedGlobalRange = ($0.boxes[0].start, $0.boxes[0].start + $0.allLeafRegions()[0].length); $0.commitText("") }),
            ("", " ", { $0.setCaret(global: $0.boxes[0].start) }),
        ] {
            let (c, _) = canvas(body: body, author: author, underlineAuthor: true)
            let before = try currentQuote(c)
            setup(c)
            c.insertNewline()
            let after = try currentQuote(c)
            XCTAssertEqual(after.id, before.id)
            XCTAssertEqual(after.author, before.author)
            XCTAssertTrue(after.text.isEmpty)
        }

        let (cShift, _) = canvas(body: "", author: "Ada Lovelace", underlineAuthor: true)
        cShift.setCaret(global: cShift.boxes[0].start)
        let beforeShift = try currentQuote(cShift)
        pressReturn(cShift, shift: true)
        XCTAssertEqual(try currentQuote(cShift), beforeShift)
        XCTAssertEqual(cShift.boxes.count, 2)

        let (cResize, _) = canvas(author: "Ada")
        let qResize = try XCTUnwrap(region(cResize, .quoteAuthor(BlockID("q"))))
        cResize.selectedGlobalRange = (qResize.globalStart, qResize.globalStart + qResize.length)
        cResize.commitText("")
        for width: CGFloat in [280, 700] {
            cResize.frame.size.width = width; cResize.setParagraphsWidthIfNeeded(width); cResize.layoutSubtreeIfNeeded()
            XCTAssertEqual(cResize.caretRect(forGlobal: cResize.head).minX, cResize.boxes[0].frame.midX, accuracy: 0.5)
        }
        cResize.commitText("A")
        XCTAssertEqual(qResize.layout.attributedString.string, "A")

        let (cNest, _) = canvas(author: "Ada")
        cNest.setBlocks([.blockQuote(BlockQuote(id: BlockID("outer"), children: cNest.currentBlocks(), collapsed: false))], width: 400)
        cNest.layoutSubtreeIfNeeded()
        let outer = try XCTUnwrap(cNest.boxes.first { $0.id == BlockID("outer") })
        let nested = try XCTUnwrap(region(cNest, .pullQuote(BlockID("q"))))
        cNest.setCaret(global: nested.globalStart + 2)
        cNest.insertNewline()
        XCTAssertEqual(nested.layout.attributedString.string, "Qu\note")
        guard case .blockQuote(let result)? = cNest.currentBlocks().first, result.id == outer.id else { return XCTFail() }
        XCTAssertEqual(result.children.count, 1)
    }

    func test_authorReturn_routingIsUnchanged() {
        for keyCode: UInt16? in [36, 76, nil] {
            let (c, q) = canvas(author: "Ada")
            c.setCaret(global: region(c, .quoteAuthor(BlockID("q")))!.globalStart + 1)
            if let keyCode { pressReturn(c, keyCode: keyCode) } else { c.insertNewline() }
            XCTAssertEqual(region(c, .quoteAuthor(BlockID("q")))?.layout.attributedString.string, keyCode == nil ? "Ada" : "A\nda")
            XCTAssertEqual(q.layout.attributedString.string, "Quote")
        }
    }

    func test_paragraphReturn_routingIsUnchanged() {
        for viaSelector in [false, true] {
            let c = makeCanvas([para("p", "Body")], width: 400)
            c.setCaret(global: c.boxes[0].start + 2)
            if viaSelector { c.insertNewline() } else { pressReturn(c) }
            XCTAssertEqual(c.currentParagraphs().map(\.text), viaSelector ? ["Bo", "dy"] : ["Bo\ndy"])
        }
    }

    func test_codeReturn_routingIsUnchanged() {
        for viaSelector in [false, true] {
            let c = makeCanvas([codeBlock("c", language: "swift", "code")], width: 400)
            let code = c.allLeafRegions().last!
            c.setCaret(global: code.globalStart + 2)
            if viaSelector { c.insertNewline() } else { pressReturn(c) }
            XCTAssertEqual(code.layout.attributedString.string, viaSelector ? "code" : "co\nde")
        }
    }

    func test_shiftReturn_leavesQuoteWithoutChangingAuthor() {
        let (c, q) = canvas(author: "Ada")
        c.setCaret(global: q.globalStart + 2)
        pressReturn(c, shift: true)
        assertExited(c, q)
    }
}
