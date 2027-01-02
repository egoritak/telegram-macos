import XCTest
import Foundation
import LoomCore
@testable import RichTextEditorViews
@testable import RichTextEditorCore

@available(macOS 12, *)
final class CodeLanguageRegionTests: AppKitTestCase {
    private func code(_ canvas: DocumentCanvasSession) -> CodeBlock? {
        var blocks = canvas.currentBlocks()
        if case .blockQuote(let quote)? = blocks.first { blocks = quote.children }
        return blocks.compactMap { if case .code(let code) = $0 { return code }; return nil }.first
    }

    func test_boxGeometryRegionsFontAndResolverAlignment() {
        let block = codeBlock("c", language: "Swift", "ab")
        let canvas = makeCanvas([block], width: 300)
        let box = canvas.boxes[0]
        XCTAssertEqual(box.size, DocumentTree.documentSize(Document(blocks: [block])))
        let regions = canvas.allLeafRegions()
        XCTAssertEqual(regions.count, 2)
        let language = regions[0], text = regions[1]
        XCTAssertEqual(text.length, 2)
        XCTAssertEqual(language.ref, .codeLanguage(BlockID("c")))
        XCTAssertEqual(language.globalStart, box.start + 1)
        XCTAssertEqual(language.length, 5)
        XCTAssertEqual(text.ref, .code(BlockID("c")))
        XCTAssertEqual(text.globalStart, language.globalStart + language.length + 2)
        let font = LoomFont.attribute(language.layout.attributedString.attribute(.font, at: 0, effectiveRange: nil))
        XCTAssertTrue(font?.isBold == true)
        XCTAssertEqual(code(canvas)?.language, "Swift")
        XCTAssertNil(code(makeCanvas([codeBlock("c", language: "  ", "ab")]))?.language)

        let empty = makeCanvas([codeBlock("c", language: nil, "ab")], width: 300)
        let fields = empty.allLeafRegions()
        let extent = fields[1].canvasOrigin.y - fields[0].canvasOrigin.y
        XCTAssertEqual(empty.boxes[0].frame.height, box.frame.height, accuracy: 0.5)
        XCTAssertGreaterThan(extent, BlockMetrics.shared["codeLanguage"])
        XCTAssertEqual(fields[1].canvasOrigin.y - empty.boxes[0].frame.minY, CGFloat(RustBlockPage.metrics(pageMargin: 0).verticalInset) + extent, accuracy: 0.01)

        XCTAssertLessThan(canvas.closestGlobalPosition(to: CGPoint(x: language.canvasOrigin.x + 1, y: language.canvasOrigin.y + 1)), text.globalStart)
        XCTAssertGreaterThanOrEqual(canvas.closestGlobalPosition(to: CGPoint(x: text.canvasOrigin.x + 1, y: text.canvasOrigin.y + 1)), text.globalStart)

        let doc = Document(blocks: [para("p", "before"), codeBlock("c", language: "swift", "let x = 1")])
        let v = makeCanvas(doc.blocks)
        let tree = DocumentTree.build(from: doc)
        XCTAssertEqual(v.documentSize, DocumentTree.documentSize(doc))
        let cb = v.allLeafRegions()
        XCTAssertEqual(cb[2].globalStart, PositionResolver.globalPosition(of: .code(BlockID("c")), offset: 0, in: tree))
        XCTAssertEqual(cb[1].globalStart, PositionResolver.globalPosition(of: .codeLanguage(BlockID("c")), offset: 0, in: tree))
        XCTAssertEqual(v.leafRegion(containingGlobal: v.boxes[1].start + 2)?.region.ref, .codeLanguage(BlockID("c")))
        XCTAssertEqual(v.leafRegion(containingGlobal: cb[2].globalStart + 1)?.region.ref, .code(BlockID("c")))

        let qv = makeCanvas([.blockQuote(BlockQuote(id: BlockID("q"), children: [para("p", "hi")]))])
        XCTAssertNil(qv.leafRegion(containingGlobal: qv.boxes[0].start))
    }

    func test_typingNewlineReturnAndAttributesInCodeAndLanguage() {
        let v = makeCanvas([codeBlock("c", language: nil, "x")])
        v.setCaret(global: v.boxes[0].start + 1)
        XCTAssertTrue(v.isCaretInCodeBlock())
        v.commitText("s")
        let box = v.boxes[0]
        XCTAssertEqual(LoomFont.attribute(v.allLeafRegions()[0].layout.attributedString.attribute(.font, at: 0, effectiveRange: nil)),
                       StyleSheet.codeLanguageFont)
        v.commitText("h")
        XCTAssertEqual(code(v)?.language, "sh")
        XCTAssertEqual(code(v)?.text, "x")

        v.setCaret(global: v.allLeafRegions()[1].globalStart + 1)
        v.commitText("z"); v.commitText("\n")
        XCTAssertEqual(code(v)?.text, "xz\n")
        XCTAssertEqual(code(v)?.language, "sh")
        XCTAssertEqual(v.boxes.count, 1)

        v.setCaret(global: box.start + 2)
        v.insertNewline()
        XCTAssertEqual(v.head, v.allLeafRegions()[1].globalStart)
        XCTAssertEqual(code(v)?.language, "sh")

        v.setCaret(global: v.allLeafRegions()[1].globalStart)
        v.setCodeBlockLanguage("Swift")
        XCTAssertEqual(v.caretCodeBlockLanguage(), "Swift")
        v.setCaret(global: box.start + 1)
        v.setCodeBlockLanguage(nil)
        XCTAssertNil(v.caretCodeBlockLanguage())
        XCTAssertNil(code(v)?.language)

        let v2 = makeCanvas([para("p", "a"), codeBlock("c", language: nil, "x")])
        v2.setCaret(global: v2.boxes[0].start + v2.allLeafRegions()[0].length)
        XCTAssertTrue(v2.performCommand("moveRight:"))
        let next = v2.head
        XCTAssertEqual(next, v2.boxes[1].start + 1)
        XCTAssertLessThan(next, v2.allLeafRegions()[2].globalStart)
    }

    func test_backspaceReplaceToggleAndUndoInLanguage() {
        let vStep = makeCanvas([para("p", "before"), codeBlock("c", language: "swift", "let x = 1")])
        vStep.setCaret(global: vStep.boxes[1].start + 1)
        vStep.performDeleteBackward()
        XCTAssertEqual(vStep.boxes.count, 2)
        XCTAssertEqual(code(vStep)?.language, "swift")
        XCTAssertEqual(vStep.head, vStep.boxes[0].start + vStep.allLeafRegions()[0].length)

        let vEmpty = makeCanvas([codeBlock("c", language: nil, "")])
        vEmpty.setCaret(global: vEmpty.boxes[0].start + 1)
        vEmpty.performDeleteBackward()
        if case .paragraph = vEmpty.currentBlocks()[0] {} else { XCTFail() }

        let v = makeCanvas([codeBlock("c", language: "swift", "let x = 1")])
        let box = v.boxes[0]
        v.setCaret(global: box.start + 1)
        v.performDeleteBackward()
        XCTAssertEqual(code(v)?.language, "swift")

        v.setCaret(global: box.start + 6)
        v.performDeleteBackward()
        XCTAssertEqual(code(v)?.language, "swif")
        XCTAssertTrue(v.performCommand("undo:"))
        XCTAssertEqual(code(v)?.language, "swift")

        let b2 = v.boxes[0]
        v.selectedGlobalRange = (b2.start + 5, b2.start + 6)
        v.performDeleteBackward()
        XCTAssertEqual(code(v)?.language, "swif")
        XCTAssertEqual(v.selFrom, v.selTo)

        v.selectedGlobalRange = (b2.start + 1, b2.start + 5)
        v.commitText("rb")
        XCTAssertEqual(code(v)?.language, "rb")

        v.replace(globalRange: (b2.start + 1, b2.start + 3), withText: "kotlin")
        XCTAssertEqual(code(v)?.language, "kotlin")
        XCTAssertEqual(code(v)?.text, "let x = 1")

        v.setCaret(global: v.allLeafRegions()[1].globalStart)
        v.makeCodeBlock()
        XCTAssertFalse(v.currentBlocks().contains { if case .code = $0 { return true }; return false })

        let vPara = makeCanvas([para("p", "let x = 1")])
        vPara.setCaret(global: vPara.boxes[0].start)
        vPara.makeCodeBlock()
        XCTAssertGreaterThanOrEqual(vPara.head, vPara.allLeafRegions()[1].globalStart)
    }

    func test_formatsLinksAndAtomsAreInertInCodeAndLanguage() {
        let v = makeCanvas([codeBlock("c", language: "swift", "let x")])
        let box = v.boxes[0]
        v.selectedGlobalRange = (box.start + 1, box.start + 6)
        let before = NSAttributedString(attributedString: v.allLeafRegions()[0].layout.attributedString)
        v.toggleBold(); v.toggleItalic(); v.toggleUnderline(); v.toggleStrikethrough(); v.toggleSpoiler(); v.toggleInlineCode()
        v.setLink("https://example.org")
        XCTAssertEqual(v.allLeafRegions()[0].layout.attributedString, before)
        XCTAssertNil(v.allLeafRegions()[0].layout.attributedString.attribute(.link, at: 0, effectiveRange: nil))

        v.setCaret(global: box.start + 6)
        v.insertEmoji(id: "1", altText: "🙂"); v.insertFormula(latex: "x^2")
        XCTAssertEqual(code(v)?.language, "swift")

        v.setCaret(global: v.allLeafRegions()[1].globalStart + 2)
        v.insertEmoji(id: "1", altText: "🙂"); v.insertFormula(latex: "x^2")
        XCTAssertEqual(code(v)?.text, "let x")

        v.selectedGlobalRange = (v.allLeafRegions()[1].globalStart + 1, v.allLeafRegions()[1].globalStart + 3)
        v.insertFormula(latex: "x^2")
        XCTAssertEqual(code(v)?.text, "let x")

        let vp = makeCanvas([para("p", "ab")])
        vp.selectedGlobalRange = (vp.boxes[0].start, vp.boxes[0].start + 2)
        vp.toggleBold()
        XCTAssertTrue(runs(vp, "p").first?.attributes.bold == true)
        vp.setCaret(global: vp.boxes[0].start + 1)
        vp.insertEmoji(id: "1", altText: "🙂"); vp.insertFormula(latex: "x^2")
        XCTAssertEqual(vp.allLeafRegions().first?.layout.attributedString.string, "a\u{FFFC}\u{FFFC}b")
    }

    func test_nestedLanguageStraddleFlatteningAndMarkedText() {
        for insert in [nil, "Z"] as [String?] {
            let v = makeCanvas([.blockQuote(BlockQuote(id: BlockID("q"), children: [codeBlock("c", language: "swift", "abc")])), para("p", "after")], width: 400)
            let langStart = v.allLeafRegions()[0].globalStart, after = v.allLeafRegions()[2].globalStart
            XCTAssertEqual(v.leafRegion(containingGlobal: langStart)?.region.ref, .codeLanguage(BlockID("c")))
            XCTAssertEqual(v.leafRegion(containingGlobal: langStart + 3)?.region.ref, .codeLanguage(BlockID("c")))
            XCTAssertEqual(v.leafRegion(containingGlobal: after + 2)?.region.ref, .paragraph(BlockID("p")))
            v.selectedGlobalRange = (langStart + 3, after + 2)
            if let insert { v.commitText(insert) } else { v.performDeleteBackward() }
            XCTAssertEqual(code(v)?.language, "swi" + (insert ?? ""))
            XCTAssertEqual(code(v)?.text, "")
            XCTAssertEqual(v.currentParagraphs().first?.text, "ter")
        }

        for sep in ["\n", "\r", "\r\n", "\u{2028}", "\u{2029}"] {
            let text = "x" + sep + "y"
            let flat = "x" + String(repeating: " ", count: sep.utf16.count) + "y"
            let v = makeCanvas([codeBlock("c", language: "swift", "abcd")], width: 400)
            let box = v.boxes[0]
            let from = box.start + 3
            v.replace(globalRange: (from, from + 1), withText: text)
            XCTAssertEqual(code(v)?.language, "sw" + flat + "ft")
            XCTAssertEqual(v.view.selectedRange(), NSMakeRange(from + text.utf16.count, 0))
            v.selectedGlobalRange = (from + text.utf16.count, from)
            v.commitText(text)
            XCTAssertEqual(code(v)?.language, "sw" + flat + "ft")
            v.setCaret(global: from); v.commitText(text)
            XCTAssertEqual(code(v)?.language, "sw" + flat + flat + "ft")
            v.replace(globalRange: (from, v.allLeafRegions()[1].globalStart + 2), withText: text)
            XCTAssertEqual(code(v)?.language, "sw" + flat)
            XCTAssertEqual(code(v)?.text, "cd")
        }

        let vm = makeCanvas([codeBlock("c", language: "swift", "abcd")], width: 400)
        let bm = vm.boxes[0]
        let start = bm.start + 3
        vm.setCaret(global: start)
        let marked = "x\r\n😀\u{2028}y"
        vm.view.setMarkedText(marked, selectedRange: NSMakeRange(marked.utf16.count, 0), replacementRange: NSMakeRange(NSNotFound, 0))
        XCTAssertEqual(code(vm)?.language, "swx  😀 yift")
        XCTAssertEqual(vm.view.markedRange(), NSMakeRange(start, marked.utf16.count))
        vm.view.insertText("z", replacementRange: NSMakeRange(NSNotFound, 0))
        XCTAssertEqual(code(vm)?.language, "swzift")
        XCTAssertEqual(code(vm)?.text, "abcd")
    }
}
