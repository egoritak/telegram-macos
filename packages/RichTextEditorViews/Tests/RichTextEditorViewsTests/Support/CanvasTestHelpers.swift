import Foundation
import LoomCore
import LoomUI
import PlatformServices
@testable import RichTextEditorViews
import RichTextEditorCore
import XCTest

final class FakePasteboard: TextPasteboard {
    var string: String? { didSet { richFragment = nil } }
    var richFragment: Data?
    var hasStrings: Bool { !(string ?? "").isEmpty }
    func write(_ string: String, richFragment: Data?) { (self.string, self.richFragment) = (string, richFragment) }
}

func cell(_ id: String, _ text: String) -> Cell {
    Cell(id: BlockID(id), blocks: [.paragraph(ParagraphBlock(id: BlockID(id + "p"), runs: [TextRun(text: text)]))])
}

private var retainedTestWindows: [TestWindow] = []

@discardableResult
func showInWindow(_ view: TestHostView) -> TestWindow {
    let window = makeTestWindow()
    guard let content = window.contentView else { preconditionFailure("The window has no content") }
    content.addSubview(view)
    view.frame = content.bounds
    window.makeFirstResponder(view)
    return window
}

@available(macOS 12, *)
func makeCanvas(_ blocks: [Block], width: CGFloat = 320, height: CGFloat = 600, host: Bool = false) -> DocumentCanvasSession {
    makeCanvas(blocks.map { .core($0) }, width: width, height: height, host: host)
}

@available(macOS 12, *)
func makeCanvas(_ blocks: [CanvasModelBlock], width: CGFloat = 320, height: CGFloat = 600, host: Bool = false) -> DocumentCanvasSession {
    prepareTestPlatform()
    let v = DocumentCanvasSession()
    v.setModelBlocks(blocks, width: width)
    v.frame = CGRect(x: 0, y: 0, width: width, height: height)
    if host { retainedTestWindows.append(showInWindow(v.view)) }
    v.layoutSubtreeIfNeeded()
    return v
}

@available(macOS 12, *)
func canvas(_ texts: [String], height: CGFloat = 300) -> DocumentCanvasSession {
    makeCanvas(texts.enumerated().map { para("p\($0.offset)", $0.element) }, width: 300, height: height)
}

func tableBlock(_ rows: [Cell]..., header: Bool = false, id: String = "t", compact: Bool = false, bordered: Bool = true) -> Block {
    .table(TableBlock(id: BlockID(id), columns: rows[0].map { _ in ColumnSpec(width: 120) },
                      rows: rows.enumerated().map { Row(id: BlockID("r\($0.offset)"), isHeader: header && $0.offset == 0, cells: $0.element) },
                      compact: compact, bordered: bordered))
}

func sampleTable(_ id: String = "t", twoRows: Bool = false) -> Block {
    let first = [cell("a", "Alpha"), cell("b", "Beta")]
    return twoRows ? tableBlock(first, [cell("c", "Gamma"), cell("d", "Delta")], id: id) : tableBlock(first, id: id)
}

@available(macOS 12, *)
func canvasWithTable(_ table: Block = sampleTable(), height: CGFloat = 600) -> DocumentCanvasSession {
    makeCanvas([para("top", "Top"), table, para("bot", "Bot")], height: height)
}

@available(macOS 12, *)
func twoParagraphCanvas() -> DocumentCanvasSession {
    makeCanvas([para("a", "Alpha"), para("b", "Beta")], width: 300, height: 200)
}

func para(_ id: String, _ text: String = "", style: ParagraphStyleName = .body, list: ListMembership? = nil) -> Block {
    .paragraph(ParagraphBlock(id: BlockID(id), style: style, list: list, runs: text.isEmpty ? [] : [TextRun(text: text)]))
}

func codeBlock(_ id: String, language: String? = nil, _ text: String = "") -> Block {
    .code(CodeBlock(id: BlockID(id), language: language, runs: text.isEmpty ? [] : [TextRun(text: text)]))
}

@available(macOS 12, *)
func region(_ v: DocumentCanvasSession, _ ref: TextNodeRef) -> LeafTextRegion? {
    v.allLeafRegions().first { $0.ref == ref }
}

@available(macOS 12, *)
func assertUndo<Value: Equatable>(in canvas: DocumentCanvasSession, _ value: @autoclosure () -> Value?, from old: Value, to new: Value, file: StaticString = #filePath, line: UInt = #line) {
    for (command, expected) in [("", new), ("undo:", old), ("redo:", new)] {
        if !command.isEmpty {
            XCTAssertEqual(canvas.allowsCommand(named: command), true, file: file, line: line)
            XCTAssertTrue(canvas.performCommand(command), file: file, line: line)
        }
        layout(canvas)
        XCTAssertEqual(value(), expected, file: file, line: line)
    }
}

@available(macOS 12, *)
func canvasWith(_ text: String) -> (DocumentCanvasSession, Int) {
    let v = makeCanvas([para("p", text)], height: 200)
    return (v, region(v, .paragraph(BlockID("p")))!.globalStart)
}

@available(macOS 12, *)
func layout(_ canvas: DocumentCanvasSession) {
    canvas.layoutSubtreeIfNeeded()
    canvas.layoutSubtreeIfNeeded()
}

@available(macOS 12, *)
func caret(_ v: DocumentCanvasSession, _ pos: Int) {
    v.selectedGlobalRange = (pos, pos)
}

@available(macOS 12, *)
func selectParagraph(_ v: DocumentCanvasSession, _ id: String, _ lo: Int, _ hi: Int) {
    let r = v.allLeafRegions().first { $0.ref == .paragraph(BlockID(id)) }!
    v.selectedGlobalRange = (r.globalStart + lo, r.globalStart + hi)
}

@available(macOS 12, *)
func runs(_ v: DocumentCanvasSession, _ id: String) -> [TextRun] {
    for b in v.currentBlocks() { if case .paragraph(let p) = b, p.id == BlockID(id) { return p.runs } }
    return []
}

@available(macOS 12, *)
func cellInfo(_ v: DocumentCanvasSession, _ row: Int, _ col: Int) -> (blocks: Int, firstText: String, runs: [TextRun])? {
    guard let model = tables(v).first,
          model.rows.indices.contains(row), model.rows[row].cells.indices.contains(col) else { return nil }
    let blocks = model.rows[row].cells[col].blocks
    guard case .paragraph(let first)? = blocks.first else { return nil }
    return (blocks.count, first.text, first.runs)
}

@available(macOS 12, *)
func cellRuns(_ v: DocumentCanvasSession, _ row: Int, _ col: Int) -> [TextRun] {
    cellInfo(v, row, col)?.runs ?? []
}

@available(macOS 12, *)
func tables(_ v: DocumentCanvasSession) -> [TableBlock] {
    v.currentBlocks().compactMap { if case .table(let t) = $0 { return t }; return nil }
}

@available(macOS 12, *)
func hasTable(_ v: DocumentCanvasSession) -> Bool { !tables(v).isEmpty }

@available(macOS 12, *)
func pressReturn(_ canvas: DocumentCanvasSession, keyCode: UInt16 = 36, shift: Bool = false, in window: LoomPlatformWindow? = nil) {
    sendKey(keyEvent("\r", code: keyCode, shift: shift, in: window), to: canvas)
}

@available(macOS 12, *)
func shownParagraph(_ attribute: Any?, _ expected: PlatformParagraph) -> PlatformParagraph? {
    (attribute as? NSObject)?.isEqual(expected.attribute) == true ? expected : nil
}

@available(macOS 12, *)
class AppKitTestCase: XCTestCase {
    override func setUp() {
        super.setUp()
        prepareTestPlatform()
    }

    func host(_ paragraphs: [ParagraphBlock]) -> (DocumentCanvasSession, TestWindow) { host(blocks: paragraphs.map { .paragraph($0) }) }

    func host(blocks: [Block]) -> (DocumentCanvasSession, TestWindow) {
        let canvas = DocumentCanvasSession()
        canvas.setBlocks(blocks, width: 400)
        let window = hostInWindow(canvas)
        canvas.layoutSubtreeIfNeeded()
        return (canvas, window)
    }

    @discardableResult
    func hostInWindow(_ canvas: DocumentCanvasSession) -> TestWindow { showInWindow(canvas.view) }

    @discardableResult
    func hostInWindow(_ view: TestHostView) -> TestWindow { showInWindow(view) }
}

@available(macOS 12, *)
func hostedControls(_ provider: @escaping (MediaControlsContext) -> TestHostView?) -> (MediaControlsContext) -> HostedMediaControls? {
    { context in provider(context).map { HostedMediaControls(view: $0, context: context) } }
}

@available(macOS 12, *)
extension DocumentCanvasSession {
    func setParagraphs(_ paragraphs: [ParagraphBlock], width: CGFloat) { setBlocks(paragraphs.map { .paragraph($0) }, width: width) }
    func currentParagraphs() -> [ParagraphBlock] { currentBlocks().compactMap { if case .paragraph(let p) = $0 { return p }; return nil } }

    func mediaArea(_ id: BlockID) -> CGRect {
        guard let box = boxes.first(where: { $0.id == id }), case .media(let area, _, _) = box.content else { return .zero }
        return area.offsetBy(dx: box.frame.minX, dy: box.frame.minY)
    }
}

extension PlatformColor {
    static let purple = PlatformColor(red: 0.5, green: 0, blue: 0.5)
    static let red = PlatformColor(red: 1, green: 0, blue: 0)
    static let blue = PlatformColor(red: 0, green: 0, blue: 1)
}
