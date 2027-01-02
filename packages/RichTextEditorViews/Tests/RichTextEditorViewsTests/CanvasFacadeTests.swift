import XCTest
import Foundation
@testable import RichTextEditorViews
import RichTextEditorCore

@available(macOS 12, *)
final class CanvasFacadeTests: AppKitTestCase {
    private func makeEditor(_ blocks: [Block], width: CGFloat = 320, height: CGFloat = 480) -> RichTextEditorView {
        let e = RichTextEditorView(frame: CGRect(x: 0, y: 0, width: width, height: height))
        e.document = Document(blocks: blocks)
        e.view.layoutSubtreeIfNeeded()
        return e
    }

    private func simpleTable(_ id: String = "t") -> Block {
        .table(TableBlock(id: BlockID(id), columns: [ColumnSpec(width: 120), ColumnSpec(width: 120)],
            rows: [Row(id: BlockID(id + "r0"), isHeader: true, cells: [cell("a", "Name"), cell("b", "Role")]),
                   Row(id: BlockID(id + "r1"), cells: [cell("c", "Ada"), cell("d", "Eng")])]))
    }

    func test_roundTripsInterleavedBlocksAndStructuralEdits() {
        let e = makeEditor([para("a", "Title", style: .heading1), para("b", "Body one."), para("c", "Body two.")])
        XCTAssertEqual(e.document.blocks.count, 3)
        guard case .paragraph(let p0) = e.document.blocks[0] else { return XCTFail() }
        XCTAssertEqual(p0.style, .heading1)

        let eOrder = makeEditor([simpleTable("t0"), para("a", "Alpha"), simpleTable("t1"), simpleTable("t2"), para("b", "Beta")])
        XCTAssertEqual(eOrder.document.blocks.count, 5)
        selectParagraph(eOrder.canvas, "a", 2, 2)
        eOrder.canvas.insertNewline()
        XCTAssertEqual(eOrder.document.blocks.count, 6)
        eOrder.canvas.setCaret(global: eOrder.canvas.boxes.first { $0.id == eOrder.canvas.order[2] }!.start)
        eOrder.canvas.performDeleteBackward()
        XCTAssertEqual(eOrder.document.blocks.count, 5)

        let eImg = makeEditor([para("a", "Alpha")])
        eImg.canvas.setModelBlocks([
            .core(para("a", "Alpha")),
            .media(MediaBlock(id: BlockID("img"), kind: .image, mediaID: "x", caption: [TextRun(text: "Cap")])),
            .core(simpleTable()),
            .core(para("b", "Beta")),
        ], width: eImg.view.bounds.width)
        eImg.view.layoutSubtreeIfNeeded()
        let out = eImg.canvas.currentModelBlocks()
        XCTAssertEqual(out.count, 4)
        guard case .media(let img) = out[1] else { return XCTFail() }
        XCTAssertEqual(img.caption.map(\.text).joined(), "Cap")
    }

    func test_facadeFormatListUndoMediaTableAndHeightReflow() {
        let e = makeEditor([para("p", "Hello")])
        let h0 = e.canvas.frame.height
        e.selectAll()
        e.canvas.setList(.bullet); e.canvas.setParagraphStyle(.heading1); e.canvas.toggleItalic()
        e.canvas.toggleBold()
        guard case .paragraph(let p)? = e.document.blocks.first else { return XCTFail() }
        XCTAssertTrue((p.list?.marker, p.style) == (.bullet, .heading1))
        XCTAssertTrue(p.runs.allSatisfy { $0.attributes.italic && $0.attributes.bold })
        XCTAssertTrue(e.canvas.performCommand("undo:"))
        guard case .paragraph(let p2)? = e.document.blocks.first else { return XCTFail() }
        XCTAssertTrue(p2.runs.allSatisfy { !$0.attributes.bold })

        e.canvas.selectedGlobalRange = (e.canvas.documentSize, e.canvas.documentSize)
        e.canvas.insertNewline(); e.view.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(e.canvas.frame.height, h0)

        e.insertMediaBlock(kind: "image", mediaID: "img")
        XCTAssertTrue(e.canvas.currentModelBlocks().contains { if case .media = $0 { return true }; return false })

        let et = makeEditor([simpleTable()], height: 600)
        selectParagraph(et.canvas, "dp", 0, 0)
        et.canvas.insertTableRowBelow(); et.canvas.setTableColumnAlignment(.center); et.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(et.canvas.root.tables[BlockID("t")]?.block.rowCount, 3)
        guard case .table(let tm)? = et.document.blocks.first else { return XCTFail() }
        XCTAssertEqual(tm.rows[1].cells[1].horizontalAlignment, .center)
    }

    func testRejectedOpeningKeepsTheCurrentDocumentSelectionAndUndo() throws {
        let editor = makeEditor([para("p", "אבגדהו")])
        let canvas = editor.canvas
        let original = try XCTUnwrap(editor.opening())
        selectParagraph(canvas, "p", 5, 1)
        let selection = canvas.selectedGlobalRange
        canvas.mark("ni", selecting: NSRange(location: 1, length: 1), replacing: NSRange(location: NSNotFound, length: 0))
        let edited = try XCTUnwrap(editor.opening())
        let marked = canvas.markedRange, composing = canvas.selection
        XCTAssertNotEqual(edited, original)
        for invalid in [[], [2, 0], Array(edited.dropLast())] {
            XCTAssertFalse(editor.load(opening: invalid))
            XCTAssertEqual(editor.opening(), edited)
            XCTAssertEqual(canvas.markedRange, marked)
            XCTAssertEqual(canvas.selection, composing)
        }
        canvas.commitText("你")
        XCTAssertEqual(canvas.currentParagraphs().first?.text, "א你ו")
        XCTAssertTrue(canvas.performCommand("undo:"))
        XCTAssertEqual(editor.opening(), original)
        XCTAssertTrue(canvas.selectedGlobalRange == selection)
        XCTAssertEqual(canvas.allowsCommand(named: "redo:"), true)
        XCTAssertTrue(editor.load(opening: edited))
        XCTAssertEqual(editor.opening(), edited)
        XCTAssertFalse(canvas.hasMarkedText())
        XCTAssertEqual(canvas.allowsCommand(named: "undo:"), false)
        XCTAssertEqual(canvas.allowsCommand(named: "redo:"), false)
    }

    func testOpeningPreservesUnsupportedActionsOnlyWhenEditingTheOriginal() {
        let action = ButtonAction.unsupported(kind: "opaque", payload: "original")
        let row = ButtonRowBlock(id: BlockID("row"), buttons: [ButtonRef(label: [TextRun(text: "Do")], action: action)])
        let packet = RustBlockEditor.opening([.core(.buttonRow(row))], direction: .auto)
        let copy = RichTextEditorView()
        XCTAssertTrue(copy.load(opening: packet))
        XCTAssertEqual(copy.canvas.root.buttonRows[row.id]?.buttons.first?.action, action)
        for host in [false, true] {
            let editor = makeEditor([para("p", "Body")])
            editor.canvas.moveCaretToEnd()
            if host {
                editor.canvas.pasteboard = FakePasteboard()
                editor.canvas.hostPasteFragmentProvider = { packet }
                editor.canvas.pasteFromPasteboard()
            } else {
                editor.insert(opening: packet)
            }
            XCTAssertEqual(editor.canvas.root.buttonRows.values.first?.buttons.first?.action, .disabled)
        }
    }

    func testSelectionKeepsMediaButExternalInsertOnlyImportsCaptions() throws {
        let caption = [TextRun(text: "Caption")]
        let items: [CanvasModelBlock] = [
            .media(MediaBlock(id: BlockID("m"), kind: .image, mediaID: "foreign", caption: caption)),
            .mediaGroup(MediaGroupBlock(id: BlockID("g"), mediaIDs: ["one", "two"], caption: caption))
        ]
        for item in items {
            let source = makeEditor([para("empty")])
            source.canvas.setModelBlocks([.core(para("a", "Start")), item, .core(para("b", "End"))], width: 320)
            XCTAssertNil(source.selectionOpening())
            source.selectAll()
            let selection = try XCTUnwrap(source.selectionOpening())
            let copy = RichTextEditorView()
            XCTAssertTrue(copy.load(opening: selection))
            let blocks = copy.canvas.currentModelBlocks()
            guard blocks.count == 3 else { return XCTFail() }
            switch blocks[1] {
            case .media(let photo): XCTAssertEqual(photo.mediaID, "foreign")
            case .mediaGroup(let group): XCTAssertEqual(group.mediaIDs, ["one", "two"])
            default: XCTFail()
            }
            let target = makeEditor([para("target")])
            let before = try XCTUnwrap(target.opening())
            target.insert(opening: [2, 0])
            XCTAssertEqual(target.opening(), before)
            target.insert(opening: selection)
            XCTAssertEqual(target.canvas.currentParagraphs().map(\.text).joined(), "StartCaptionEnd")
            XCTAssertEqual(target.canvas.currentParagraphs().count, target.canvas.currentModelBlocks().count)
            XCTAssertTrue(target.canvas.performCommand("undo:"))
            XCTAssertEqual(target.opening(), before)
        }
    }

    func test_outgoingSnapshotsStabilityAndEquality() {
        func hosted(_ blocks: [RichTextOutgoingBlock]) -> RichTextEditorView {
            let e = RichTextEditorView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
            _ = hostInWindow(e.view); e.setOutgoingBlocks(blocks); e.view.layoutSubtreeIfNeeded()
            return e
        }
        let eEmpty = hosted([])
        XCTAssertEqual(eEmpty.canvas.outgoingBlocks().count, 1)
        eEmpty.canvas.commitText("hello")
        guard case .paragraph(let p) = eEmpty.canvas.outgoingBlocks().first else { return XCTFail() }
        XCTAssertEqual(p.runs.map(\.text).joined(), "hello")

        let eEdit = hosted([.paragraph(ParagraphBlock(id: BlockID("p"), runs: [TextRun(text: "text")]))])
        let snap = eEdit.canvas.outgoingBlocks()
        eEdit.canvas.selectedGlobalRange = (1, 3); eEdit.view.layoutSubtreeIfNeeded()
        XCTAssertEqual(eEdit.canvas.outgoingBlocks(), snap)
        eEdit.canvas.toggleBold(); XCTAssertNotEqual(eEdit.canvas.outgoingBlocks(), snap)
        let fmt = eEdit.canvas.outgoingBlocks()
        eEdit.canvas.selectedGlobalRange = (5, 5); eEdit.canvas.commitText("more")
        XCTAssertNotEqual(eEdit.canvas.outgoingBlocks(), fmt)

        let paraB = ParagraphBlock(id: BlockID("p"), runs: [TextRun(text: "text")])
        let tbl = TableBlock(id: BlockID("table"), columns: [ColumnSpec(width: 100)], rows: [Row(id: BlockID("row"), isHeader: true, cells: [Cell(id: BlockID("cell"), blocks: [.paragraph(paraB)])])])
        let eNested = hosted([.table(tbl), .code(CodeBlock(id: BlockID("code"), language: nil, runs: [TextRun(text: "code")])), .blockQuote(children: [.paragraph(paraB)], collapsed: false)])
        let nSnap = eNested.canvas.outgoingBlocks()
        for _ in 0..<3 { eNested.view.layoutSubtreeIfNeeded(); XCTAssertEqual(eNested.canvas.outgoingBlocks(), nSnap) }

        let mediaBlocks: [RichTextOutgoingBlock] = [.media(kind: "map", mediaID: "one", caption: [TextRun(text: "caption")], spoiler: false), .mediaGroup(kind: "collage", mediaIDs: ["two", "three"], caption: [], spoilers: [false, true])]
        let eMedia = hosted(mediaBlocks)
        let mSnap = eMedia.canvas.outgoingBlocks()
        eMedia.setOutgoingBlocks(mSnap); XCTAssertEqual(eMedia.canvas.outgoingBlocks(), mSnap)
        for rep in [RichTextOutgoingBlock.media(kind: "map", mediaID: "one", caption: [TextRun(text: "changed")], spoiler: false),
                    .media(kind: "map", mediaID: "one", caption: [TextRun(text: "caption")], spoiler: true)] {
            eMedia.setOutgoingBlocks([rep, mediaBlocks[1]]); XCTAssertNotEqual(eMedia.canvas.outgoingBlocks(), mSnap)
        }
        eMedia.setOutgoingBlocks([mediaBlocks[0], .mediaGroup(kind: "collage", mediaIDs: ["three", "two"], caption: [], spoilers: [false, true])])
        XCTAssertNotEqual(eMedia.canvas.outgoingBlocks(), mSnap)
    }
}
