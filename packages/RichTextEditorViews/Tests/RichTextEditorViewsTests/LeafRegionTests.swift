import XCTest
import Foundation
@testable import RichTextEditorViews
import RichTextEditorCore

@available(macOS 12, *)
final class LeafRegionTests: AppKitTestCase {
    func testCaretLookupsMatchDocumentOrderAroundMediaContainersAndButtons() throws {
        let button = ButtonRef(label: [TextRun(text: "Go")], action: .url("https://example.org"))
        let cell = Cell(id: BlockID("cell"), blocks: [.paragraph(ParagraphBlock(id: BlockID("inside"), runs: [TextRun(text: "text")]))])
        let view = makeCanvas([
            .core(.paragraph(ParagraphBlock(id: BlockID("start"), runs: []))),
            .media(MediaBlock(id: BlockID("photo"), kind: .image, mediaID: "x", caption: [TextRun(text: "caption")])),
            .core(.buttonRow(ButtonRowBlock(id: BlockID("empty")))),
            .core(.blockQuote(BlockQuote(id: BlockID("quote"), children: [
                .paragraph(ParagraphBlock(id: BlockID("child"), runs: [TextRun(text: "😀")])),
                .buttonRow(ButtonRowBlock(id: BlockID("nested"), buttons: [button, button]))
            ]))),
            .core(.blockQuote(BlockQuote(id: BlockID("closed"), children: [
                .buttonRow(ButtonRowBlock(id: BlockID("hidden"), buttons: [button]))
            ], collapsed: true))),
            .core(.table(TableBlock(id: BlockID("t"), columns: [ColumnSpec(width: 120)], rows: [Row(id: BlockID("r"), cells: [cell])]))),
            .core(.code(CodeBlock(id: BlockID("code"), language: "swift", runs: [TextRun(text: "x")]))),
            .core(.pullQuote(PullQuote(id: BlockID("q"), runs: [TextRun(text: "quote")], author: [TextRun(text: "author")]))),
            .core(.buttonRow(ButtonRowBlock(id: BlockID("last"), buttons: [button])))
        ], width: 400)
        func checkPositions() throws {
            let editor = try XCTUnwrap(view.editor)
            let boxes = view.boxes.filter { view.order.contains($0.id) }
            let quote = try XCTUnwrap(region(view, .paragraph(BlockID("child"))))
            let inside = try XCTUnwrap(region(view, .paragraph(BlockID("inside"))))
            let rows = view.boxes.filter { if case .buttons = $0.content { return true }; return false }
            XCTAssertEqual(rows.map(\.id), ["empty", "nested", "last"].map(BlockID.init))
            let gap = view.mediaArea(BlockID("photo"))
            let texts = boxes.map { block in view.root.regions([block]).first { if case .codeLanguage = $0.ref { return false }; return true } }
            for pos in -1 ... view.documentSize + 1 {
                let i = boxes.indices.first { pos <= (texts[$0]?.globalStart ?? boxes[$0].start) + (texts[$0]?.length ?? 0) } ?? boxes.count - 1
                let hit = try XCTUnwrap(editor.box(at: pos) ?? nil)
                XCTAssertEqual(hit.block, i)
                XCTAssertEqual(view.order[hit.block], boxes[i].id)
                XCTAssertEqual(hit.index, max(0, min(pos - (texts[i]?.globalStart ?? boxes[i].start), texts[i]?.length ?? 0)))
                let caret = view.caretRect(forGlobal: pos)
                let overImage = caret.height == gap.height && caret.minY == gap.minY
                XCTAssertEqual(overImage, pos == boxes[1].start)
                XCTAssertEqual(overImage ? hit.block : nil, pos == boxes[1].start ? 1 : nil)
                XCTAssertEqual(overImage ? view.order[hit.block] : nil, pos == boxes[1].start ? BlockID("photo") : nil)
                let contains = { (r: LeafTextRegion) in pos >= r.globalStart && pos <= r.globalStart + r.length }
                XCTAssertEqual(view.leafRegion(containingGlobal: pos)?.region.ref == quote.ref, contains(quote))
                XCTAssertEqual(view.activeTable(at: pos)?.box.id, contains(inside) ? BlockID("t") : nil)
                let row = rows.first { pos >= $0.start && pos < $0.start + $0.size }
                if let row, case let .buttons(pills, _) = row.content {
                    let index = pos - row.start - 1
                    XCTAssertTrue(row.frame.intersects(caret))
                    guard pills.indices.contains(index) else { XCTAssertEqual(caret.minX, row.frame.minX); continue }
                    let pill = pills[index], point = row.at(CGPoint(x: pill.midX, y: pill.midY))
                    let pressed = try XCTUnwrap(editor.buttonRowPill(at: point) ?? nil)
                    XCTAssertEqual(rows[pressed.block].id, row.id)
                    XCTAssertEqual(pressed.index, index)
                    XCTAssertEqual(view.closestGlobalPosition(to: point), pos)
                } else {
                    XCTAssertFalse(rows.contains { $0.frame.intersects(caret) })
                }
            }
        }
        try checkPositions()
        view.setCaret(global: view.firstRenderableGlobal())
        view.commitText("before 😀")
        try checkPositions()
    }

    func testPointLookupsMatchDocumentOrderAcrossStructuralGapsAndEdits() {
        let cell = Cell(id: BlockID("cell"), blocks: [.paragraph(ParagraphBlock(id: BlockID("inner"), runs: [TextRun(text: "two")]))])
        let view = makeCanvas([
            .paragraph(ParagraphBlock(id: BlockID("first"), runs: [TextRun(text: "😀")])),
            .table(TableBlock(id: BlockID("t"), columns: [ColumnSpec(width: 120)], rows: [Row(id: BlockID("r"), cells: [cell])])),
            .pullQuote(PullQuote(id: BlockID("q"), runs: [TextRun(text: "three")], author: [TextRun(text: "four")])),
            .code(CodeBlock(id: BlockID("code"), language: "swift", runs: [TextRun(text: "five")])),
            .paragraph(ParagraphBlock(id: BlockID("empty"), runs: []))
        ], width: 400)
        func checkPositions() {
            let regions = view.allLeafRegions()
            for position in -1 ... view.documentSize + 1 {
                let expected = regions.first { position >= $0.globalStart && position <= $0.globalStart + $0.length }
                let hit = view.leafRegion(containingGlobal: position)
                XCTAssertEqual(hit?.region.ref, expected?.ref)
                XCTAssertEqual(hit?.local, expected.map { position - $0.globalStart })
                if let expected, case .paragraph(let id) = expected.ref {
                    let placed = view.boxes.first { $0.id == id }
                    XCTAssertEqual(placed?.start, expected.globalStart)
                    XCTAssertEqual(placed.map { position - $0.start }, position - expected.globalStart)
                }
            }
        }
        checkPositions()
        view.setCaret(global: view.firstRenderableGlobal())
        view.commitText("before ")
        checkPositions()
        view.moveCaretToEnd()
        view.commitText("after")
        checkPositions()
    }

    func test_paragraphBox_yieldsOneLeafRegion_atItsTextSpan() {
        let p = ParagraphBlock(id: BlockID("p"), runs: [TextRun(text: "Hello")])
        let regions = makeCanvas([.paragraph(p)], width: 300).allLeafRegions()
        XCTAssertEqual(regions.count, 1)
        XCTAssertEqual(regions[0].globalStart, 1)
        XCTAssertEqual(regions[0].length, 5)
        XCTAssertEqual(regions[0].ref, .paragraph(BlockID("p")))
    }

    func test_mediaBox_yieldsOneCaptionRegion_atNodeStartPlus2() {
        let img = RichTextEditorViews.MediaBlock(id: BlockID("i"), kind: .image, mediaID: "x",
                             caption: [TextRun(text: "Cap")])
        let canvas = makeCanvas([.core(para("a", "ab")), .media(img)], width: 300)
        let regions = canvas.root.regions([canvas.boxes[1]])
        XCTAssertEqual(regions.count, 1)
        XCTAssertEqual(regions[0].globalStart, 7)
        XCTAssertEqual(regions[0].ref, .caption(BlockID("i")))
    }
}
