import Foundation
import RichTextEditorCore
import TelegramRust

@available(macOS 12, *)
protocol RustBlockMeasure {
    func height(of text: RustBlockEditor.Text, width: CGFloat) -> CGFloat
    func lineHeight(of text: RustBlockEditor.Text) -> CGFloat
    func widestLine(of text: RustBlockEditor.Text, width: CGFloat) -> CGFloat
    func closestOffset(in text: RustBlockEditor.Text, width: CGFloat, to point: CGPoint) -> Int
    func authorHintWidth() -> CGFloat
    func markerIndent(ordinal: Int, level: Int, style: ParagraphStyleName) -> CGFloat
    func buttonStyle(_ button: ButtonRef) -> (isLink: Bool, badgeReserve: CGFloat)
    func buttonFit(_ button: ButtonRef, width: CGFloat, padding: CGFloat) -> (width: CGFloat, truncated: Bool)
    func mosaicBottom(mediaIDs: [String], width: CGFloat) -> CGFloat?
}

@available(macOS 12, *)
extension RustBlockEditor {
    static let measureRounds = 64

    struct Metrics {
        var spacing, nestedSpacing: [[Double]]
        var pageMargin, verticalInset, maxMediaHeight, mediaPlaceholder, groupPlaceholder, mediaInset, captionGap: Double
        var buttonHeight, buttonSpacing: Double
        var buttonLimit: Int
        var buttonPadding, buttonMinimumPadding, buttonMenuSide: Double
        var quoteLeading, quoteTrailing, quoteLines, expandGlyphSize, expandGlyphGap: Double
        var codeLeading, codeTrailing, codeLanguage: Double
        var pullQuoteSide, pullQuoteEdge, pullQuoteAuthor, cellPadding, tableBottom: Double
    }

    struct Text {
        enum Part {
            case paragraph(extraIndent: CGFloat, cellAlignment: TextAlignment?, bold: Bool)
            case codeLanguage, code
            case preview([TextRun])
            case pullQuote, author, caption
        }
        let id: BlockID
        let part: Part
    }

    struct Layout {
        let height: CGFloat
        let ordinals: [Int]
        let blocks: [Placed]
    }

    struct Placed {
        let id: BlockID
        let start: Int
        let size: Int
        let frame: CGRect
        let content: Content
    }

    enum Content {
        case paragraph(textY: CGFloat, extraIndent: CGFloat, cell: (alignment: TextAlignment, bold: Bool)?)
        case code(language: CGPoint, text: CGPoint, width: CGFloat)
        case pullQuote(text: CGPoint, author: CGPoint?, quoteHeight: CGFloat, pillWidth: CGFloat, width: CGFloat)
        case quote(contentHeight: CGFloat)
        case folded(preview: [TextRun], previewHeight: CGFloat, width: CGFloat)
        case table(border: CGFloat, scrollX: CGFloat, columns: [(left: CGFloat, width: CGFloat)], rowHeights: [CGFloat])
        case buttons(pills: [CGRect], menu: CGRect?)
        case media(area: CGRect, caption: CGPoint, width: CGFloat)
        case hidden
    }

    func layout(width: CGFloat, buttonMenu: Bool, metrics: Metrics? = nil, measure: RustBlockMeasure) -> Layout? {
        var metrics = metrics
        return measured(1, measure) { writer in
            writer.numbers(Double(width))
            writer.flags(buttonMenu)
            writer.option(metrics) { $0.metrics($1) }
            metrics = nil
        } read: { $0.layout($1) }
    }

    func closestPosition(to point: CGPoint, measure: RustBlockMeasure) -> Int? {
        measured(2, measure) { $0.bytes(3); $0.point(point) } read: { reader, _ in reader.count() }
    }

    func buttonRowPill(at point: CGPoint) -> (block: Int, index: Int)?? {
        query(4, { $0.point(point) }) { reader, _ in reader.option { $0.pair() } }
    }

    func menuButton(at point: CGPoint) -> Int?? {
        query(5, { $0.point(point) }) { reader, _ in reader.option { $0.count() } }
    }

    func tableHandle(at point: CGPoint) -> (block: Int, isColumn: Bool, index: Int)?? {
        query(6, { $0.point(point) }) { reader, _ in
            reader.option { reader in
                guard let block = reader.count(), let isColumn = reader.flag(), let index = reader.count() else { return nil }
                return (block, isColumn, index)
            }
        }
    }

    func visibleBlocks(top: CGFloat, bottom: CGFloat) -> Range<Int>? {
        query(7, { $0.numbers(Double(top), Double(bottom)) }) { reader, _ in
            reader.pair().flatMap { $0.block <= $0.index ? $0.block ..< $0.index : nil }
        }
    }

    func box(at position: Int) -> (block: Int, index: Int)?? {
        query(8, { $0.counts(position) }) { reader, _ in reader.option { $0.pair() } }
    }

    func selectedCells() -> [CGRect]? { query(9, { _ in }) { reader, _ in reader.list { $0.rect() } } }

    func setMediaHeight(_ height: CGFloat, of block: BlockID) -> Bool? {
        query(10, { $0.text(block.rawValue); $0.numbers(Double(height)) }) { reader, _ in reader.flag() }
    }

    func reveal(column: Int, of table: BlockID) -> Bool? {
        query(11, { $0.text(table.rawValue); $0.counts(column) }) { reader, _ in reader.flag() }
    }

    func wheel(x: CGFloat, y: CGFloat, over table: BlockID) -> Bool? {
        query(12, { $0.text(table.rawValue); $0.numbers(Double(x), Double(y)) }) { reader, _ in reader.flag() }
    }

    private func measured<Answer>(_ operation: UInt8, _ measure: RustBlockMeasure, _ fields: (inout RustBlockWriter) -> Void,
                                  read: (inout TelegramRustReader, [UInt32: CharacterAttributes]) -> Answer?) -> Answer? {
        var sizes = RustBlockWriter.noSizes
        for _ in 0 ..< Self.measureRounds {
            var writer = RustBlockWriter()
            fields(&writer)
            guard var reader = lay(writer.packet(operation: operation, sizes: sizes)), let state = reader.u8() else { return nil }
            if state == 1 {
                guard let answer = read(&reader, marks), reader.isAtEnd else { return nil }
                return answer
            }
            guard let questions = reader.list({ $0.slice().map { Array($0) } }), reader.isAtEnd else { return nil }
            var answers = RustBlockWriter()
            answers.counts(questions.count)
            for question in questions {
                var asked = TelegramRustReader(question)
                answers.text(bytes: question)
                guard asked.answer(into: &answers, measure, marks), asked.isAtEnd else { return nil }
            }
            sizes = answers.written
        }
        assertionFailure("the block editor asks for sizes without end")
        return nil
    }
}

@available(macOS 12, *)
extension RustBlockWriter {
    mutating func point(_ point: CGPoint) { numbers(Double(point.x), Double(point.y)) }

    mutating func metrics(_ metrics: RustBlockEditor.Metrics) {
        (metrics.spacing + metrics.nestedSpacing).forEach { row in row.forEach { numbers($0) } }
        numbers(metrics.pageMargin, metrics.verticalInset, metrics.maxMediaHeight, metrics.mediaPlaceholder)
        numbers(metrics.groupPlaceholder, metrics.mediaInset, metrics.captionGap, metrics.buttonHeight, metrics.buttonSpacing)
        counts(metrics.buttonLimit)
        numbers(metrics.buttonPadding, metrics.buttonMinimumPadding, metrics.buttonMenuSide, metrics.quoteLeading)
        numbers(metrics.quoteTrailing, metrics.quoteLines, metrics.expandGlyphSize, metrics.expandGlyphGap)
        numbers(metrics.codeLeading, metrics.codeTrailing, metrics.codeLanguage, metrics.pullQuoteSide)
        numbers(metrics.pullQuoteEdge, metrics.pullQuoteAuthor, metrics.cellPadding, metrics.tableBottom)
    }
}

@available(macOS 12, *)
private extension TelegramRustReader {
    mutating func size() -> CGFloat? { f64().map { CGFloat($0) } }

    mutating func point() -> CGPoint? {
        guard let x = size(), let y = size() else { return nil }
        return CGPoint(x: x, y: y)
    }

    mutating func rect() -> CGRect? {
        guard let origin = point(), let width = size(), let height = size() else { return nil }
        return CGRect(x: origin.x, y: origin.y, width: width, height: height)
    }

    mutating func pair() -> (block: Int, index: Int)? {
        guard let block = count(), let index = count() else { return nil }
        return (block, index)
    }

    mutating func layout(_ marks: [UInt32: CharacterAttributes]) -> RustBlockEditor.Layout? {
        guard let height = size(), let ordinals = list({ $0.count() }), let blocks = list({ reader -> RustBlockEditor.Placed? in
            guard let id = reader.id(), let start = reader.count(), let size = reader.count(), let frame = reader.rect(),
                  let content = reader.content(marks) else { return nil }
            return RustBlockEditor.Placed(id: id, start: start, size: size, frame: frame, content: content)
        }) else { return nil }
        return RustBlockEditor.Layout(height: height, ordinals: ordinals, blocks: blocks)
    }

    mutating func content(_ marks: [UInt32: CharacterAttributes]) -> RustBlockEditor.Content? {
        switch u8() {
        case 0:
            guard let textY = size(), let indent = size(), let cell = option({ reader -> (TextAlignment, Bool)? in
                guard let alignment = reader.choice(TextAlignment.self), let bold = reader.flag() else { return nil }
                return (alignment, bold)
            }) else { return nil }
            return .paragraph(textY: textY, extraIndent: indent, cell: cell)
        case 1:
            guard let language = point(), let text = point(), let width = size() else { return nil }
            return .code(language: language, text: text, width: width)
        case 2:
            guard let text = point(), let author = option({ $0.point() }), let height = size(), let pill = size(),
                  let width = size() else { return nil }
            return .pullQuote(text: text, author: author, quoteHeight: height, pillWidth: pill, width: width)
        case 3:
            return size().map { .quote(contentHeight: $0) }
        case 4:
            guard let preview = runs(marks), let height = size(), let width = size() else { return nil }
            return .folded(preview: preview, previewHeight: height, width: width)
        case 5:
            guard let border = size(), let scroll = size(), let columns = list({ reader -> (left: CGFloat, width: CGFloat)? in
                guard let left = reader.size(), let width = reader.size() else { return nil }
                return (left, width)
            }), let heights = list({ $0.size() }) else { return nil }
            return .table(border: border, scrollX: scroll, columns: columns, rowHeights: heights)
        case 6:
            guard let pills = list({ $0.rect() }), let menu = option({ $0.rect() }) else { return nil }
            return .buttons(pills: pills, menu: menu)
        case 7:
            guard let area = rect(), let caption = point(), let width = size() else { return nil }
            return .media(area: area, caption: caption, width: width)
        case 8:
            return .hidden
        default:
            return nil
        }
    }

    mutating func measuredText(_ marks: [UInt32: CharacterAttributes]) -> RustBlockEditor.Text? {
        guard let id = id(), let tag = u8() else { return nil }
        let part: RustBlockEditor.Text.Part
        switch tag {
        case 0:
            guard let indent = size(), let alignment = option({ $0.choice(TextAlignment.self) }), let bold = flag() else { return nil }
            part = .paragraph(extraIndent: indent, cellAlignment: alignment, bold: bold)
        case 1: part = .codeLanguage
        case 2: part = .code
        case 3:
            guard let preview = runs(marks) else { return nil }
            part = .preview(preview)
        case 4: part = .pullQuote
        case 5: part = .author
        case 6: part = .caption
        default: return nil
        }
        return RustBlockEditor.Text(id: id, part: part)
    }

    mutating func answer(into answers: inout RustBlockWriter, _ measure: RustBlockMeasure,
                         _ marks: [UInt32: CharacterAttributes]) -> Bool {
        switch u8() {
        case 0:
            guard let text = measuredText(marks), let width = size() else { return false }
            answers.numbers(Double(measure.height(of: text, width: width)))
        case 1:
            guard let text = measuredText(marks) else { return false }
            answers.numbers(Double(measure.lineHeight(of: text)))
        case 2:
            guard let text = measuredText(marks), let width = size() else { return false }
            answers.numbers(Double(measure.widestLine(of: text, width: width)))
        case 3:
            guard let text = measuredText(marks), let width = size(), let point = point() else { return false }
            answers.counts(measure.closestOffset(in: text, width: width, to: point))
        case 4:
            answers.numbers(Double(measure.authorHintWidth()))
        case 5:
            guard let ordinal = count(), let level = count(), let style = choice(ParagraphStyleName.self) else { return false }
            answers.numbers(Double(measure.markerIndent(ordinal: ordinal, level: level, style: style)))
        case 6:
            guard let button = attributes(marks)?.button else { return false }
            let style = measure.buttonStyle(button)
            answers.flags(style.isLink)
            answers.numbers(Double(style.badgeReserve))
        case 7:
            guard let button = attributes(marks)?.button, let width = size(), let padding = size() else { return false }
            let fit = measure.buttonFit(button, width: width, padding: padding)
            answers.numbers(Double(fit.width))
            answers.flags(fit.truncated)
        case 8:
            guard let mediaIDs = list({ $0.string() }), let width = size() else { return false }
            answers.option(measure.mosaicBottom(mediaIDs: mediaIDs, width: width)) { $0.numbers(Double($1)) }
        default:
            return false
        }
        return true
    }
}
