import Foundation
import RichTextEditorCore

@available(macOS 12, *)
final class RustBlockEditor {
    enum Field: UInt8 { case text, language, author, title }

    enum Movement: UInt8 {
        case left, right, wordLeft, wordRight, paragraphBackward, paragraphForward, documentStart, documentEnd
    }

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

    init?(blocks: [CanvasModelBlock], direction: DocumentLayoutDirection) { return nil }

    func current() -> Reply? { nil }
    func open(_ blocks: [CanvasModelBlock], direction: DocumentLayoutDirection) -> Reply? { nil }

    func setSelection(anchor: Int, head: Int) -> Reply? { nil }
    func selectAll() -> Reply? { nil }
    func selectWord(at position: Int) -> Reply? { nil }
    func selectParagraph(at position: Int) -> Reply? { nil }
    func move(_ movement: Movement, extending: Bool) -> Reply? { nil }
    func moveVertically(down: Bool, place: Int, firstLine: Bool, lastLine: Bool, atEdge: Bool, extending: Bool) -> Reply? { nil }
    func moveAlongLine(forward: Bool, extending: Bool, lineStarts: [Int]) -> Reply? { nil }
    func delete(to movement: Movement, forward: Bool) -> Reply? { nil }
    func tab(backwards: Bool) -> Reply? { nil }

    func commitText(_ text: String) -> Reply? { nil }
    func commitText(_ text: String, replacing range: NSRange) -> Reply? { nil }
    func markText(_ text: String, selected: NSRange, replacing range: NSRange?) -> Reply? { nil }
    func unmarkText() -> Reply? { nil }
    func discardMarkedText() -> Reply? { nil }
    func insertNewline() -> Reply? { nil }
    func insertReturn(leavingBlock: Bool) -> Reply? { nil }
    func performDeleteBackward() -> Reply? { nil }
    func performDeleteForward() -> Reply? { nil }

    func selectionTargets() -> [Target]? { nil }
    func restyle(_ targets: [Target]) -> Reply? { nil }
    func type(as attributes: CharacterAttributes) -> Reply? { nil }

    func setParagraphStyle(_ style: ParagraphStyleName) -> Reply? { nil }
    func setList(_ marker: ListMarker?) -> Reply? { nil }
    func toggleChecklist(_ block: BlockID) -> Reply? { nil }
    func indent() -> Reply? { nil }
    func outdent() -> Reply? { nil }
    func toggleCollapsed(_ block: BlockID) -> Reply? { nil }
    func makeQuote() -> Reply? { nil }
    func makePullQuote() -> Reply? { nil }
    func makeCodeBlock() -> Reply? { nil }
    func setCodeLanguage(_ language: String) -> Reply? { nil }

    func insertMediaBlock(kind: MediaKind, mediaID: String) -> Reply? { nil }
    func insertMediaGroup(kind: MediaGroupKind, mediaIDs: [String]) -> Reply? { nil }
    func addToMediaGroup(_ block: BlockID, mediaIDs: [String]) -> Reply? { nil }
    func setMediaGroupKind(_ block: BlockID, _ kind: MediaGroupKind) -> Reply? { nil }
    func makeMediaGroup(from block: BlockID, kind: MediaGroupKind, adding mediaIDs: [String]) -> Reply? { nil }
    func selectCollageTile(group: BlockID, index: Int) -> Reply? { nil }
    func removeCollageTile(group: BlockID, index: Int) -> Reply? { nil }
    func replaceMedia(_ block: BlockID, tile: Int?, mediaID: String) -> Reply? { nil }
    func setMediaSpoiler(_ block: BlockID, tile: Int?, spoiler: Bool) -> Reply? { nil }
    func deleteMediaBlock(_ block: BlockID) -> Reply? { nil }

    func insertButtonRow(with button: ButtonRef) -> Reply? { nil }
    func appendButton(_ button: ButtonRef, row: BlockID) -> Reply? { nil }
    func setButtonRowAlignment(rowID: BlockID, _ alignment: ButtonRowAlignment) -> Reply? { nil }
    func deleteButtonRow(rowID: BlockID) -> Reply? { nil }
    func insertInlineButton(with button: ButtonRef) -> Reply? { nil }
    func insertAtom(_ attributes: CharacterAttributes?, replacing position: Int?) -> Reply? { nil }
    func replaceAtom(at position: Int, with attributes: CharacterAttributes?) -> Reply? { nil }

    func insertTable(rows: Int, columns: Int) -> Reply? { nil }
    func insertRow(above: Bool) -> Reply? { nil }
    func insertColumn(left: Bool) -> Reply? { nil }
    func deleteRows() -> Reply? { nil }
    func deleteColumns() -> Reply? { nil }
    func setColumnAlignment(_ alignment: TextAlignment) -> Reply? { nil }
    func setCellBackground(_ color: RGBAColor?) -> Reply? { nil }
    func toggleTableBordered() -> Reply? { nil }
    func toggleTableCompact() -> Reply? { nil }
    func selectTable(_ table: BlockID, _ selection: TableStructuralSelection) -> Reply? { nil }

    func copy(allowingMedia: Bool) -> (text: String, blocks: [CanvasModelBlock])? { nil }
    func cut(allowingMedia: Bool) -> Reply? { nil }
    func paste(_ blocks: [CanvasModelBlock], presentMedia: [String]) -> Reply? { nil }
    func pasteText(_ text: String) -> Reply? { nil }

    func undo() -> Reply? { nil }
    func redo() -> Reply? { nil }
}
