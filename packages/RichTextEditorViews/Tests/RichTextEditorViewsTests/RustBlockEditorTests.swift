import Foundation
import LoomCore
import LoomUI
import PlatformServices
import RichTextEditorCore
import XCTest
@testable import RichTextEditorViews

@available(macOS 12, *)
private let width: CGFloat = 360

@available(macOS 12, *)
private func document() -> [CanvasModelBlock] {
    let button = ButtonRef(label: [TextRun(text: "Open")], action: .url("https://telegram.org"), color: .primary)
    let core: [Block] = [
        para("h", "Title", style: .heading1),
        para("p", "A paragraph that is long enough to wrap onto a second line of the narrow test page."),
        para("b", "Bullet", list: ListMembership(marker: .bullet)),
        para("o", "Ordered", list: ListMembership(marker: .ordered)),
        para("k", "Done", list: ListMembership(marker: .checklist, checked: true)),
        .code(CodeBlock(id: BlockID("c"), language: "swift", runs: [TextRun(text: "let a = 1\nlet b = 2")])),
        .pullQuote(PullQuote(id: BlockID("q"), runs: [TextRun(text: "Said once")], author: [TextRun(text: "Someone")])),
        para("after", "After the pull quote"),
        .blockQuote(BlockQuote(id: BlockID("bq"), children: [para("bqp", "Quoted"), para("bqq", "Twice")])),
        .blockQuote(BlockQuote(id: BlockID("fq"), children: [para("fqp", "One\nTwo\nThree\nFour\nFive")], collapsed: true)),
        tableBlock([cell("a", "Alpha"), cell("d", "Beta")], [cell("e", "Gamma"), cell("f", "Delta")]),
        .buttonRow(ButtonRowBlock(id: BlockID("br"), buttons: [button, button])),
        para("r", "שלום עולם"),
        para("empty"),
    ]
    return core.map { .core($0) } + [
        .media(MediaBlock(id: BlockID("m"), kind: .image, mediaID: "1", caption: [TextRun(text: "Caption")])),
        .mediaGroup(MediaGroupBlock(id: BlockID("g"), mediaIDs: ["2", "3"], caption: [TextRun(text: "Album")])),
        .core(para("end", "End")),
    ]
}

@available(macOS 12, *)
private final class Session {
    let editor: RustBlockEditor
    let page: RustBlockPage
    private var metrics: RustBlockEditor.Metrics? = RustBlockPage.metrics(pageMargin: BlockMetrics.pageMargin)

    convenience init(_ blocks: [CanvasModelBlock]) throws {
        try self.init(XCTUnwrap(RustBlockEditor(blocks: blocks, direction: .auto)))
    }

    init(_ editor: RustBlockEditor) throws {
        prepareTestPlatform()
        page = RustBlockPage(mapper: AttributedStringMapper())
        self.editor = editor
        try step(editor.current())
    }

    @discardableResult
    func step(_ reply: RustBlockEditor.Reply?, file: StaticString = #filePath, line: UInt = #line) throws -> RustBlockEditor.Reply {
        let reply = try XCTUnwrap(reply, "the editor refused the step", file: file, line: line)
        page.apply(reply)
        return reply
    }

    func layout() throws -> RustBlockEditor.Layout {
        let laid = try XCTUnwrap(editor.layout(width: width, buttonMenu: false, metrics: metrics, measure: page))
        metrics = nil
        return laid
    }

    func start(of ref: TextNodeRef) throws -> Int {
        try XCTUnwrap(page.regions(try layout().blocks).first { $0.ref == ref }, "no text \(ref)").globalStart
    }

    func caret(_ ref: TextNodeRef, _ offset: Int) throws {
        let position = try start(of: ref) + offset
        try step(editor.setSelection(anchor: position, head: position))
    }

    func text(_ id: String, _ field: RustBlockEditor.Field = .text) -> String? {
        page.fields[.init(id: BlockID(id), field: field)]?.layout.attributedString.string
    }

    func assertPageMatchesDocument(_ step: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let fresh = try Session(try XCTUnwrap(editor.document(), file: file, line: line))
        _ = try fresh.layout()
        _ = try layout()
        XCTAssertEqual(Set(page.fields.keys), Set(fresh.page.fields.keys), step, file: file, line: line)
        for (slot, field) in fresh.page.fields {
            guard let kept = page.fields[slot] else { continue }
            let name = "\(step): \(slot.id.rawValue) \(slot.field)"
            XCTAssertTrue(kept.layout.attributedString.isEqual(to: field.layout.attributedString),
                          "\(name): \(kept.layout.attributedString) != \(field.layout.attributedString)", file: file, line: line)
            XCTAssertEqual(kept.style, field.style, name, file: file, line: line)
            XCTAssertEqual(kept.list, field.list, name, file: file, line: line)
        }
        func shape(_ page: RustBlockPage) -> [String] {
            let tables = page.tables.map { id, table in
                "\(id.rawValue) \(table.block.columns) \(table.block.bordered) \(table.block.compact) "
                    + table.block.rows.map { $0.cells.map { "\($0.id.rawValue) \($0.horizontalAlignment)" }.joined() }.joined()
            }
            let rows = page.buttonRows.map { "\($0.key.rawValue) \($0.value)" }
            return (tables + rows + page.media.keys.map(\.rawValue)).sorted()
        }
        XCTAssertEqual(shape(page), shape(fresh.page), step, file: file, line: line)
    }
}

@available(macOS 12, *)
final class RustBlockEditorTests: XCTestCase {
    func testTheDocumentComesBackAsItWentIn() throws {
        let session = try Session(document())
        let back = try XCTUnwrap(session.editor.document())
        XCTAssertEqual(back.count, document().count)
        for (sent, received) in zip(document(), back) { XCTAssertEqual(received, sent) }
        try session.assertPageMatchesDocument("open")
    }

    func testAnEditorOpenedFromItsBytesTakesTheSameSteps() throws {
        let bold = CharacterAttributes(bold: true, link: "https://telegram.org")
        let blocks = document() + [.core(.paragraph(ParagraphBlock(id: BlockID("s"), runs: [TextRun(text: "Linked", attributes: bold)])))]
        let made = try Session(blocks), bytes = try XCTUnwrap(made.editor.opening())
        let opened = try Session(try XCTUnwrap(RustBlockEditor(opening: bytes)))
        try opened.assertPageMatchesDocument("open from bytes")
        var results: [[UInt8]] = []
        for session in [made, opened] {
            let editor = session.editor
            let start = try session.start(of: .paragraph(BlockID("s")))
            try session.step(editor.setSelection(anchor: start, head: start + 6))
            var targets = try XCTUnwrap(editor.selectionTargets())
            XCTAssertEqual(targets.map(\.attributes), [bold])
            for index in targets.indices { targets[index].attributes.italic = true }
            try session.step(editor.restyle(targets))
            try session.caret(.paragraph(BlockID("p")), 1)
            try session.step(editor.commitText("typed"))
            try session.step(editor.undo())
            try session.assertPageMatchesDocument("format, type, undo")
            results.append(try XCTUnwrap(editor.opening()))
        }
        XCTAssertEqual(results[0], results[1])
        XCTAssertNotEqual(results[0], bytes)
    }

    func testEveryStepKeepsThePageEqualToTheDocument() throws {
        let session = try Session(document()), editor = session.editor
        func check(_ name: String) throws { try session.assertPageMatchesDocument(name) }

        try session.caret(.paragraph(BlockID("b")), 6)
        try session.step(editor.commitText("s"))
        XCTAssertEqual(session.text("b"), "Bullets")
        try check("type")

        var reply = try session.step(editor.markText("n", selected: NSRange(location: 1, length: 0), replacing: nil))
        XCTAssertEqual(reply.marked?.length, 1)
        reply = try session.step(editor.markText("にほん", selected: NSRange(location: 3, length: 0), replacing: nil))
        XCTAssertEqual(reply.marked?.length, 3)
        XCTAssertEqual(session.text("b"), "Bulletsにほん")
        try check("mark")
        reply = try session.step(editor.commitText("日本"))
        XCTAssertNil(reply.marked)
        XCTAssertEqual(session.text("b"), "Bullets日本")
        try check("commit composition")
        try session.step(editor.markText("zhong", selected: NSRange(location: 5, length: 0), replacing: nil))
        try session.step(editor.discardMarkedText())
        XCTAssertEqual(session.text("b"), "Bullets日本")
        try check("cancel composition")
        try session.step(editor.markText("中", selected: NSRange(location: 1, length: 0), replacing: nil))
        reply = try session.step(editor.unmarkText())
        XCTAssertNil(reply.marked)
        XCTAssertEqual(session.text("b"), "Bullets日本中")
        try check("unmark")

        try session.step(editor.performDeleteBackward())
        XCTAssertEqual(session.text("b"), "Bullets日本")
        try check("delete")
        try session.step(editor.undo())
        XCTAssertEqual(session.text("b"), "Bullets日本中")
        try check("undo")
        try session.step(editor.redo())
        XCTAssertEqual(session.text("b"), "Bullets日本")
        try check("redo")

        try session.step(editor.insertNewline())
        try check("newline")
        try session.step(editor.paste([.core(para("x1", "Pasted")), .core(para("x2", "Twice"))], presentMedia: []))
        try check("paste")
        try session.step(editor.pasteText("one\ntwo"))
        try check("paste text")

        let from = try session.start(of: .paragraph(BlockID("h"))) + 2, to = try session.start(of: .paragraph(BlockID("p"))) + 4
        try session.step(editor.setSelection(anchor: from, head: to))
        try session.step(editor.performDeleteBackward())
        try check("delete across paragraphs")

        try session.caret(.paragraph(BlockID("ap")), 5)
        try session.step(editor.insertRow(above: false))
        XCTAssertEqual(session.page.tables[BlockID("t")]?.block.rows.count, 3)
        try check("table row")
        try session.step(editor.commitText("!"))
        try check("type in a cell")

        try session.caret(.paragraph(BlockID("end")), 3)
        try session.step(editor.insertButtonRow(with: ButtonRef(label: [TextRun(text: "Copy")], action: .copyText("x"))))
        XCTAssertEqual(session.page.buttonRows.count, 2)
        try check("button")

        try session.caret(.paragraph(BlockID("r")), 4)
        try session.step(editor.commitText(" דוד"))
        XCTAssertEqual(session.text("r"), "שלום דוד עולם")
        try check("right to left")

        try session.caret(.code(BlockID("c")), 3)
        try session.step(editor.commitText("x"))
        try session.caret(.quoteAuthor(BlockID("q")), 7)
        try session.step(editor.commitText("y"))
        try session.caret(.caption(BlockID("m")), 7)
        try session.step(editor.commitText("z"))
        XCTAssertEqual(session.text("c"), "letx a = 1\nlet b = 2")
        XCTAssertEqual(session.text("q", .author), "Someoney")
        XCTAssertEqual(session.text("m"), "Captionz")
        try check("code, author, caption")
    }

    func testLayoutGivesEveryBlockAFrameAndThePageDrawsIt() throws {
        let session = try Session(document())
        let laid = try session.layout()
        let ids = Set(laid.blocks.map(\.id))
        for block in try XCTUnwrap(session.editor.document()) {
            let id: BlockID
            switch block {
            case .core(let core): id = core.id
            case .media(let media): id = media.id
            case .mediaGroup(let group): id = group.id
            }
            XCTAssertTrue(ids.contains(id), "\(id.rawValue) has no frame")
        }
        for block in laid.blocks {
            if case .hidden = block.content { continue }
            XCTAssertGreaterThan(block.frame.width, 0, block.id.rawValue)
            XCTAssertGreaterThan(block.frame.height, 0, block.id.rawValue)
            XCTAssertLessThanOrEqual(block.frame.maxY, laid.height + 0.5, block.id.rawValue)
        }
        let viewport = CGRect(x: 0, y: 0, width: width, height: laid.height)
        let paints = session.page.paint(laid.blocks, in: viewport, theme: .light)
        var covered = 0
        for paint in paints {
            guard case let .culled(_, inside) = paint else { return XCTFail("a block is drawn unculled") }
            XCTAssertFalse(inside.isEmpty)
            covered += 1
        }
        XCTAssertEqual(covered, try XCTUnwrap(session.editor.document()).count)
        var theme = LoomTheme.light
        let drawn = session.page.decorations(laid, in: viewport, dark: false, theme: &theme)
        XCTAssertEqual(drawn.marks.blocks.map(\.id).sorted(), ["b", "bq", "fq", "k", "o"])
        XCTAssertEqual(drawn.code.blocks.map(\.id), ["c"])
    }

    func testTheEditorSaysWhatItAllows() throws {
        let session = try Session(document()), editor = session.editor
        try session.caret(.paragraph(BlockID("p")), 1)
        XCTAssertEqual([editor.allows(.copy), editor.allows(.undo), editor.allows(.redo)], [false, false, false])
        XCTAssertEqual([editor.allows(.selectAll), editor.allows(.buttonRow), editor.allows(.inlineButton)], [true, true, true])
        try session.step(editor.commitText("a"))
        XCTAssertEqual([editor.allows(.undo), editor.allows(.redo)], [true, false])
        try session.step(editor.undo())
        XCTAssertEqual([editor.allows(.undo), editor.allows(.redo)], [false, true])
        try session.step(editor.selectAll())
        XCTAssertTrue(editor.allows(.copy))
        try session.caret(.code(BlockID("c")), 1)
        XCTAssertEqual([editor.allows(.buttonRow), editor.allows(.inlineButton)], [false, false])
    }

    func testACodeFieldTakesItsColorsAndKeepsThemOnlyForItsText() throws {
        let session = try Session(document()), page = session.page, id = BlockID("c")
        let token = RichTextSyntaxToken(range: NSRange(location: 0, length: 3), color: PlatformColor(red: 1, green: 0, blue: 0, alpha: 1))
        func text() throws -> NSAttributedString { try XCTUnwrap(page.fields[.init(id: id, field: .text)]).layout.attributedString }
        let plain = try text().copy() as! NSAttributedString
        XCTAssertFalse(page.highlight([token], in: BlockID("p")))
        XCTAssertTrue(page.highlight([token], in: id))
        XCTAssertFalse(try text().isEqual(to: plain))
        XCTAssertFalse(page.highlight([token], in: id))
        try session.caret(.code(id), 0)
        try session.step(session.editor.commitText("_"))
        XCTAssertTrue(page.highlight([token], in: id))
        XCTAssertTrue(page.highlight([RichTextSyntaxToken(range: NSRange(location: 15, length: Int.max), color: token.color)], in: id))
        XCTAssertTrue(try text().isEqual(to: NSAttributedString(string: try text().string, attributes:
            CodeBlockBox.codeAttributes(appearance: page.mapper.appearance))))
    }

    func testTheLinesAreWhereTheSwiftEditorPutsThem() throws {
        let cases: [(String, [CanvasModelBlock])] = document().map { block in
            switch block {
            case .core(let core): (core.id.rawValue, [block])
            case .media(let media): (media.id.rawValue, [block])
            case .mediaGroup(let group): (group.id.rawValue, [block])
            }
        } + [("all", document())]
        var differences: [String] = []
        for (name, blocks) in cases {
            let canvas = makeCanvas(blocks, width: width, height: 4000)
            let session = try Session(blocks), laid = try session.layout()
            func compare(_ what: String, _ old: CGRect, _ new: CGRect) {
                let close = [old.minX - new.minX, old.minY - new.minY, old.width - new.width, old.height - new.height]
                    .allSatisfy { abs($0) < 0.5 }
                if !close { differences.append("\(name) \(what): Swift \(old) Rust \(new)") }
            }
            compare("height", CGRect(x: 0, y: 0, width: 0, height: canvas.documentHeight),
                    CGRect(x: 0, y: 0, width: 0, height: laid.height))
            let old = canvas.allLeafRegions(), new = session.page.regions(laid.blocks)
            XCTAssertEqual(old.map(\.ref), new.map(\.ref), name)
            XCTAssertEqual(old.map(\.globalStart), new.map(\.globalStart), name)
            for (old, new) in zip(old, new) where old.ref == new.ref {
                compare("\(old.ref) origin", CGRect(origin: old.canvasOrigin, size: .zero), CGRect(origin: new.canvasOrigin, size: .zero))
                let lines = old.layout.selectionRects(start: 0, end: old.length)
                let other = new.layout.selectionRects(start: 0, end: new.length)
                if lines.count != other.count { differences.append("\(name) \(old.ref) lines: Swift \(lines.count) Rust \(other.count)") }
                for (index, pair) in zip(lines, other).enumerated() { compare("\(old.ref) line \(index)", pair.0, pair.1) }
            }
        }
        XCTAssertEqual(differences, [], differences.joined(separator: "\n"))
    }
}
