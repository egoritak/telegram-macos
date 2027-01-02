import CLoomBridge
import Foundation
import LoomBridge
import RichTextEditorCore
import TelegramRust

@available(macOS 12, *)
final class RustBlockEditor {
    enum Field: UInt8 { case text, language, author, title }

    enum TableAction: UInt8 {
        case addRowAbove, addRowBelow, deleteRows, addColumnLeft, addColumnRight, deleteColumns, toggleBordered = 7, toggleCompact
    }

    enum Movement: UInt8 {
        case left, right, wordLeft, wordRight, paragraphBackward, paragraphForward, documentStart, documentEnd
    }

    enum Offer: UInt8 { case copy, undo, redo, selectAll, buttonRow, inlineButton }

    enum QuoteMenu: UInt8 { case quote, pullQuote, codeBlock }

    struct Target: Equatable {
        var id: BlockID
        var field: Field
        var from: Int
        var to: Int
        var attributes: CharacterAttributes
        var shownBold: Bool
        var shownItalic: Bool
    }

    struct Edit: Equatable {
        let path: [BlockID]
        let field: Field
        let from: Int
        let to: Int
        let runs: [TextRun]
    }

    struct Reply {
        let order: [BlockID]?
        let changed: [CanvasModelBlock]
        let edits: [Edit]
        let anchor: Int
        let head: Int
        let marked: NSRange?
        let tableSelection: (table: BlockID, kind: TableStructuralSelection)?
        let selectedTile: (group: BlockID, index: Int)?
        let canUndo: Bool
        let canRedo: Bool
        let typing: CharacterAttributes?
    }

    private let editor: LoomBridgeObject
    private(set) var marks: [UInt32: CharacterAttributes] = [:]

    convenience init?(blocks: [CanvasModelBlock], direction: DocumentLayoutDirection) {
        self.init(opening: Self.opening(blocks, direction: direction))
    }

    static func opening(_ blocks: [CanvasModelBlock], direction: DocumentLayoutDirection) -> [UInt8] {
        var writer = RustBlockWriter()
        writer.document(blocks, direction: direction)
        return writer.packet(operation: 2, sizes: [])
    }

    init?(opening: [UInt8]) {
        guard let editor = try? LoomBridgeObject(loom_editor_open(0, opening, opening.count)) else { return nil }
        self.editor = editor
    }

    func current() -> Reply? { reply(RustBlockWriter().packet(operation: 3)) }
    func open(_ blocks: [CanvasModelBlock], direction: DocumentLayoutDirection) -> Reply? {
        send(62) { $0.document(blocks, direction: direction) }
    }

    func setSelection(anchor: Int, head: Int) -> Reply? { send(0) { $0.counts(anchor, head) } }
    func selectAll() -> Reply? { send(42) }
    func selectWord(at position: Int) -> Reply? { send(40) { $0.counts(position) } }
    func selectParagraph(at position: Int) -> Reply? { send(41) { $0.counts(position) } }
    func move(_ movement: Movement, extending: Bool) -> Reply? { send(35) { $0.bytes(movement.rawValue); $0.flags(extending) } }
    func moveVertically(down: Bool, place: Int, firstLine: Bool, lastLine: Bool, atEdge: Bool, extending: Bool) -> Reply? {
        send(38) {
            $0.flags(down)
            $0.counts(place)
            $0.flags(firstLine, lastLine, atEdge, extending)
        }
    }
    func moveAlongLine(forward: Bool, extending: Bool, lineStarts: [Int]) -> Reply? {
        send(39) {
            $0.flags(forward, extending)
            $0.list(lineStarts) { $0.counts($1) }
        }
    }
    func delete(to movement: Movement, forward: Bool) -> Reply? { send(36) { $0.bytes(movement.rawValue); $0.flags(forward) } }
    func tab(backwards: Bool) -> Reply? { send(37) { $0.flags(backwards) } }

    func commitText(_ text: String) -> Reply? { send(1) { $0.text(text) } }
    func commitText(_ text: String, replacing range: NSRange) -> Reply? { send(45) { $0.text(text); $0.range(range) } }
    func markText(_ text: String, selected: NSRange, replacing range: NSRange?) -> Reply? {
        send(range == nil ? 43 : 44) {
            $0.text(text)
            $0.range(selected)
            if let range { $0.range(range) }
        }
    }
    func unmarkText() -> Reply? { send(46) }
    func discardMarkedText() -> Reply? { send(47) }
    func insertNewline() -> Reply? { send(2) }
    func insertReturn(leavingBlock: Bool) -> Reply? { send(3) { $0.flags(leavingBlock) } }
    func performDeleteBackward() -> Reply? { send(4) }
    func performDeleteForward() -> Reply? { send(5) }

    func selectionTargets() -> [Target]? { query(1, { _ in }) { reader, marks in reader.list { $0.target(marks) } } }
    func restyle(_ targets: [Target]) -> Reply? {
        send(6) {
            $0.list(targets) { writer, target in
                writer.text(target.id.rawValue)
                writer.bytes(target.field.rawValue)
                writer.counts(target.from, target.to)
                writer.mark(target.attributes)
                writer.flags(target.shownBold, target.shownItalic)
            }
        }
    }
    func type(as attributes: CharacterAttributes) -> Reply? { send(7) { $0.mark(attributes) } }

    func setParagraphStyle(_ style: ParagraphStyleName) -> Reply? { send(8) { $0.choice(style) } }
    func setList(_ marker: ListMarker?) -> Reply? { send(9) { $0.option(marker) { $0.choice($1) } } }
    func toggleChecklist(_ block: BlockID) -> Reply? { send(10) { $0.text(block.rawValue) } }
    func indent() -> Reply? { send(11) }
    func outdent() -> Reply? { send(12) }
    func toggleCollapsed(_ block: BlockID) -> Reply? { send(13) { $0.text(block.rawValue) } }
    func makeQuote() -> Reply? { send(14) }
    func makePullQuote() -> Reply? { send(15) }
    func quoteMenu(_ choice: QuoteMenu) -> Reply? { send(69) { $0.bytes(choice.rawValue) } }
    func makeCodeBlock() -> Reply? { send(16) }
    func setCodeLanguage(_ language: String) -> Reply? { send(17) { $0.text(language) } }

    func insertMediaBlock(kind: MediaKind, mediaID: String) -> Reply? { send(18) { $0.media(kind); $0.text(mediaID) } }
    func insertMediaGroup(kind: MediaGroupKind, mediaIDs: [String]) -> Reply? { send(19) { $0.group(kind); $0.texts(mediaIDs) } }
    func addToMediaGroup(_ block: BlockID, mediaIDs: [String]) -> Reply? {
        send(20) { $0.text(block.rawValue); $0.texts(mediaIDs) }
    }
    func setMediaGroupKind(_ block: BlockID, _ kind: MediaGroupKind) -> Reply? {
        send(21) { $0.text(block.rawValue); $0.group(kind) }
    }
    func makeMediaGroup(from block: BlockID, kind: MediaGroupKind, adding mediaIDs: [String]) -> Reply? {
        send(22) { $0.text(block.rawValue); $0.group(kind); $0.texts(mediaIDs) }
    }
    func selectCollageTile(group: BlockID, index: Int) -> Reply? { send(23) { $0.text(group.rawValue); $0.counts(index) } }
    func removeCollageTile(group: BlockID, index: Int) -> Reply? { send(24) { $0.text(group.rawValue); $0.counts(index) } }
    func replaceMedia(_ block: BlockID, tile: Int?, mediaID: String) -> Reply? {
        send(25) {
            $0.text(block.rawValue)
            $0.option(tile) { $0.counts($1) }
            $0.text(mediaID)
        }
    }
    func setMediaSpoiler(_ block: BlockID, tile: Int?, spoiler: Bool) -> Reply? {
        send(26) {
            $0.text(block.rawValue)
            $0.option(tile) { $0.counts($1) }
            $0.flags(spoiler)
        }
    }
    func deleteMediaBlock(_ block: BlockID) -> Reply? { send(27) { $0.text(block.rawValue) } }

    func insertButtonRow(with button: ButtonRef) -> Reply? { send(28) { $0.button(button) } }
    func appendButton(_ button: ButtonRef, row: BlockID) -> Reply? { send(29) { $0.text(row.rawValue); $0.button(button) } }
    func setButtonRowAlignment(rowID: BlockID, _ alignment: ButtonRowAlignment) -> Reply? {
        send(30) { $0.text(rowID.rawValue); $0.bytes(UInt8(alignment.rawValue)) }
    }
    func deleteButtonRow(rowID: BlockID) -> Reply? { send(31) { $0.text(rowID.rawValue) } }
    func insertInlineButton(with button: ButtonRef) -> Reply? { send(33) { $0.button(button) } }
    func insertAtom(_ attributes: CharacterAttributes?, replacing position: Int?) -> Reply? {
        send(32) {
            $0.option(attributes) { $0.mark($1) }
            $0.option(position) { $0.counts($1) }
        }
    }
    func replaceAtom(at position: Int, with attributes: CharacterAttributes?) -> Reply? {
        send(34) {
            $0.counts(position)
            $0.option(attributes) { $0.mark($1) }
        }
    }

    func insertTable(rows: Int, columns: Int) -> Reply? { send(48) { $0.counts(rows, columns) } }
    func insertRow(above: Bool) -> Reply? { send(49) { $0.flags(above) } }
    func insertColumn(left: Bool) -> Reply? { send(50) { $0.flags(left) } }
    func deleteRows() -> Reply? { send(51) }
    func deleteColumns() -> Reply? { send(52) }
    func setColumnAlignment(_ alignment: TextAlignment) -> Reply? { send(53) { $0.choice(alignment) } }
    func setCellBackground(_ color: RGBAColor?) -> Reply? { send(54) { $0.option(color) { $0.color($1) } } }
    func toggleTableBordered() -> Reply? { send(55) }
    func toggleTableCompact() -> Reply? { send(56) }
    func tableMenu(_ action: TableAction) -> Reply? { send(58) { $0.bytes(action.rawValue) } }
    func tableMenu(align alignment: TextAlignment) -> Reply? { send(58) { $0.bytes(6); $0.choice(alignment) } }
    func selectTable(_ table: BlockID, _ selection: TableStructuralSelection) -> Reply? {
        send(57) {
            $0.text(table.rawValue)
            $0.flags(selection.isColumn)
            $0.counts(selection.range.lowerBound, selection.range.upperBound)
        }
    }

    func opening() -> [UInt8]? {
        var writer = RustBlockWriter()
        writer.bytes(13)
        guard var reader = lay(writer.packet(operation: 2)), reader.u8() == 1 else { return nil }
        return Array(reader.bytes[reader.offset...])
    }

    func document() -> [CanvasModelBlock]? { opening().flatMap(Self.document) }

    static func document(_ packet: [UInt8]) -> [CanvasModelBlock]? {
        var reader = TelegramRustReader(packet), listed: [UInt32: CharacterAttributes] = [:]
        guard reader.u8() == 2, let count = reader.count() else { return nil }
        for number in 0 ..< count {
            guard let mark = reader.definition(listed) else { return nil }
            listed[UInt32(number + 1)] = mark
        }
        guard reader.choice(DocumentLayoutDirection.self) != nil, let blocks = reader.blocks(listed), reader.isAtEnd else { return nil }
        return blocks
    }

    func allows(_ offer: Offer) -> Bool {
        query(2, { $0.bytes(offer.rawValue) }) { reader, _ in reader.flag() } ?? false
    }

    func copy(allowingMedia: Bool) -> (text: String, blocks: [CanvasModelBlock])? {
        query(0, { $0.flags(allowingMedia) }) { reader, marks -> (text: String, blocks: [CanvasModelBlock])?? in
            reader.option { reader in
                guard let text = reader.string(), let blocks = reader.blocks(marks) else { return nil }
                return (text, blocks)
            }
        }.flatMap { $0 }
    }
    func cut(allowingMedia: Bool) -> Reply? { send(59) { $0.flags(allowingMedia) } }
    func paste(_ blocks: [CanvasModelBlock], presentMedia: [String]) -> Reply? {
        send(60) { $0.blocks(blocks); $0.texts(presentMedia) }
    }
    func pasteText(_ text: String) -> Reply? { send(61) { $0.text(text) } }

    func undo() -> Reply? { send(63) }
    func redo() -> Reply? { send(64) }

    func replaceButton(row: BlockID, index: Int, with button: ButtonRef?) -> Reply? {
        send(65) {
            $0.text(row.rawValue)
            $0.counts(index)
            $0.option(button) { $0.button($1) }
        }
    }
    func endTyping() -> Reply? { send(66) }
    func clearBlockSelection() -> Reply? { send(67) }
    func delete(upTo place: Int, forward: Bool) -> Reply? { send(68) { $0.counts(place); $0.flags(forward) } }

    func lay(_ packet: [UInt8]) -> TelegramRustReader? {
        guard let bytes = try? editor.use({ loom_editor_lay($0, packet, packet.count) }).bytes() else { return nil }
        return TelegramRustReader(bytes)
    }

    private func reply(_ packet: [UInt8]) -> Reply? {
        guard var reader = lay(packet), let reply = reader.reply(&marks), reader.isAtEnd else { return nil }
        return reply
    }

    private func send(_ command: UInt8, _ fields: (inout RustBlockWriter) -> Void = { _ in }) -> Reply? {
        var writer = RustBlockWriter()
        writer.bytes(command)
        fields(&writer)
        return reply(writer.packet(operation: 0))
    }

    func query<Answer>(_ kind: UInt8, _ fields: (inout RustBlockWriter) -> Void,
                               read: (inout TelegramRustReader, [UInt32: CharacterAttributes]) -> Answer?) -> Answer? {
        var writer = RustBlockWriter()
        writer.bytes(kind)
        fields(&writer)
        guard var reader = lay(writer.packet(operation: 2)), reader.u8() == 1,
              let answer = read(&reader, marks), reader.isAtEnd else { return nil }
        return answer
    }
}
