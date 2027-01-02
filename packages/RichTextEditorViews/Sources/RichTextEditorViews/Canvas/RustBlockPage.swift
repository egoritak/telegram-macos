import Foundation; import LoomCore; import LoomUI; import PlatformServices
import RichTextEditorCore

@available(macOS 12, *)
final class BlockField {
    fileprivate struct Shown: Equatable {
        var version: UInt64
        let alignment: TextAlignment
        let indent: CGFloat
        let bold: Bool
    }

    let ref: TextNodeRef
    let style: ParagraphStyleName
    let list: ListMembership?
    let paragraph: ParagraphAttributes
    let layout: BlockLayout
    var highlight: [RichTextSyntaxToken]? = []
    fileprivate var shown: Shown?

    init(ref: TextNodeRef, text: NSAttributedString, style: ParagraphStyleName = .body, list: ListMembership? = nil,
         paragraph: ParagraphAttributes = .default) {
        self.ref = ref
        self.style = style
        self.list = list
        self.paragraph = paragraph
        layout = BlockLayout(attributedString: text, width: 1)
    }

    var displayParagraphAttributes: ParagraphAttributes {
        var attributes = paragraph
        if let shown {
            attributes.alignment = shown.alignment
            attributes.firstLineIndent += shown.indent
            attributes.headIndent += shown.indent
        }
        return attributes
    }

    func display(alignment: TextAlignment?, indent: CGFloat, bold: Bool, styleSheet: StyleSheet) {
        guard alignment != nil || indent > 0 || shown != nil else { return }
        let next = Shown(version: layout.contentVersion, alignment: alignment ?? paragraph.alignment, indent: indent, bold: bold)
        guard shown != next else { return }
        shown = next
        guard layout.length > 0 else { return }
        layout.setParagraphStyle(styleSheet.paragraphStyle(for: style, attributes: displayParagraphAttributes, list: list), forceBold: bold)
        shown?.version = layout.contentVersion
    }

    func emptyLineCaretOffset(width: CGFloat, styleSheet: StyleSheet) -> CGFloat {
        let shape = styleSheet.paragraphStyle(for: style, attributes: displayParagraphAttributes, list: list)
        let indent = min(max(shape.firstIndent, 0), width)
        switch shape.alignment {
        case .center: return (indent + width) / 2
        case .right: return width
        case .left, .natural, .justified: return indent
        }
    }
}

@available(macOS 12, *)
struct TableDrawing {
    let block: TableBlock
    let under = DocumentInk<DocumentTableFrame>()
    let over = DocumentInk<DocumentTableFrame>()
}

@available(macOS 12, *)
final class RustBlockPage {
    struct Slot: Hashable {
        let id: BlockID
        let field: RustBlockEditor.Field
    }

    private struct LineKey: Hashable {
        let style: ParagraphStyleName
        let multiple, before, after: Double
    }

    private(set) var mapper: AttributedStringMapper
    var mosaic: ((_ mediaIDs: [String], _ width: CGFloat) -> [CGRect])?
    private(set) var fields: [Slot: BlockField] = [:]
    private var previews: [BlockID: BlockField] = [:]
    private(set) var tables: [BlockID: TableDrawing] = [:]
    private(set) var buttonRows: [BlockID: ButtonRowBlock] = [:]
    private(set) var media: [BlockID: CanvasModelBlock] = [:]
    var pills: [BlockID: (width: CGFloat, attachments: [ButtonTextAttachment])] = [:]
    private var owned: [BlockID: [BlockID]] = [:]
    private var lineHeights: [LineKey: CGFloat] = [:]
    private var digits: [ParagraphStyleName: CGFloat] = [:]

    private(set) lazy var authorFont = mapper.styleSheet.font(for: .caption, attributes: CharacterAttributes(bold: true, italic: true))
    private(set) lazy var authorHint = LoomCoreTextBackend.Label(quoteAuthorPlaceholderText, font: authorFont).size.width

    init(mapper: AttributedStringMapper) {
        self.mapper = mapper
    }

    static func metrics(pageMargin: CGFloat) -> RustBlockEditor.Metrics {
        let shared = BlockMetrics.shared
        func spacing(nested: Bool) -> [[Double]] {
            BlockMetrics.Kind.allCases.map { block in BlockMetrics.Kind.allCases.map { Double(shared.spacing(block, $0, nested: nested)) } }
        }
        func size(_ name: String) -> Double { Double(shared[name]) }
        return RustBlockEditor.Metrics(
            spacing: spacing(nested: false), nestedSpacing: spacing(nested: true), pageMargin: Double(pageMargin),
            verticalInset: Double(BlockBox.defaultVerticalInset), maxMediaHeight: size("maxMediaHeight"),
            mediaPlaceholder: size("mediaPlaceholder"), groupPlaceholder: size("groupPlaceholder"), mediaInset: size("mediaInset"),
            captionGap: size("captionGap"), buttonHeight: size("buttonHeight"), buttonSpacing: size("buttonSpacing"),
            buttonLimit: Int(size("buttonLimit")), buttonPadding: size("buttonPadding"),
            buttonMinimumPadding: size("buttonMinimumPadding"), buttonMenuSide: size("buttonMenuSide"),
            quoteLeading: size("quoteLeading"), quoteTrailing: size("quoteTrailing"), quoteLines: size("quoteLines"),
            expandGlyphSize: Double(BlockQuoteBox.expandGlyphSize), expandGlyphGap: Double(BlockQuoteBox.expandGlyphGap),
            codeLeading: size("codeLeading"), codeTrailing: size("codeTrailing"), codeLanguage: size("codeLanguage"),
            pullQuoteSide: size("pullQuoteSide"), pullQuoteEdge: size("pullQuoteEdge"), pullQuoteAuthor: size("pullQuoteAuthor"),
            cellPadding: Double(TableBlockBox.cellPadding), tableBottom: Double(TableBlockBox.bottomSpacing))
    }

    func apply(_ reply: RustBlockEditor.Reply) {
        if let order = reply.order {
            for id in Set(owned.keys).subtracting(order) { drop(id) }
        }
        for block in reply.changed {
            let top: BlockID
            switch block {
            case .core(let core):
                top = core.id
                drop(top)
                add(core, to: top)
            case .media(let media):
                top = media.id
                drop(top)
                addCaption(media.id, media.caption, to: top)
                self.media[top] = block
            case .mediaGroup(let group):
                top = group.id
                drop(top)
                addCaption(group.id, group.caption, to: top)
                media[top] = block
            }
        }
        for edit in reply.edits {
            guard let id = edit.path.last, let field = fields[Slot(id: id, field: edit.field)] else { continue }
            field.layout.replace(start: edit.from, end: edit.to, with: rendered(edit.runs, as: field))
            field.highlight = nil
        }
    }

    func restyle(_ mapper: AttributedStringMapper) {
        let old = self.mapper
        self.mapper = mapper
        previews = [:]
        pills = [:]
        lineHeights = [:]
        digits = [:]
        authorFont = mapper.styleSheet.font(for: .caption, attributes: CharacterAttributes(bold: true, italic: true))
        authorHint = LoomCoreTextBackend.Label(quoteAuthorPlaceholderText, font: authorFont).size.width
        for field in fields.values {
            var runs = old.runs(from: field.layout.attributedString)
            if case .quoteAuthor = field.ref { runs = quoteAuthorStripAmbientStyle(runs, textColor: old.appearance.linkColor.rgba) }
            field.layout.attributedString = rendered(runs, as: field)
            field.shown = nil
            field.highlight = nil
        }
    }

    func highlight(_ tokens: [RichTextSyntaxToken], in id: BlockID) -> Bool {
        guard let field = fields[Slot(id: id, field: .text)], case .code = field.ref else { return false }
        let text = field.layout.attributedString.string, length = text.utf16.count
        let fit = tokens.allSatisfy { $0.range.location >= 0 && $0.range.length > 0 && $0.range.length <= length - $0.range.location }
        let accepted = fit ? tokens : []
        guard accepted != field.highlight else { return false }
        field.highlight = accepted
        return field.layout.setText(text, attributes: CodeBlockBox.codeAttributes(appearance: mapper.appearance),
                                    foreground: accepted.map { ($0.range, $0.color) })
    }

    private func rendered(_ runs: [TextRun], as field: BlockField) -> NSAttributedString {
        let plain = runs.map(\.text).joined()
        switch field.ref {
        case .code:
            return NSAttributedString(string: plain, attributes: CodeBlockBox.codeAttributes(appearance: mapper.appearance))
        case .codeLanguage:
            return NSAttributedString(string: plain, attributes: CodeBlockBox.languageAttributes(appearance: mapper.appearance))
        case let .quoteAuthor(id):
            return mapper.attributedString(for: ParagraphBlock(
                id: id, style: field.style, paragraph: field.paragraph,
                runs: quoteAuthorRenderRuns(runs, textColor: mapper.appearance.linkColor.rgba)))
        case let .paragraph(id), let .pullQuote(id), let .caption(id), let .detailsTitle(id):
            return mapper.attributedString(for: ParagraphBlock(id: id, style: field.style, paragraph: field.paragraph,
                                                               list: field.list, runs: runs))
        }
    }

    private func drop(_ top: BlockID) {
        for id in owned.removeValue(forKey: top) ?? [] {
            for field: RustBlockEditor.Field in [.text, .language, .author] { fields[Slot(id: id, field: field)] = nil }
            previews[id] = nil
            tables[id] = nil
            buttonRows[id] = nil
            media[id] = nil
            pills[id] = nil
        }
    }

    private func add(_ ref: TextNodeRef, _ id: BlockID, _ field: RustBlockEditor.Field, _ runs: [TextRun],
                     style: ParagraphStyleName = .body, list: ListMembership? = nil, paragraph: ParagraphAttributes = .default) {
        let made = BlockField(ref: ref, text: NSAttributedString(string: ""), style: style, list: list, paragraph: paragraph)
        made.layout.attributedString = rendered(runs, as: made)
        fields[Slot(id: id, field: field)] = made
    }

    private func addCaption(_ id: BlockID, _ caption: [TextRun], to top: BlockID) {
        owned[top, default: []].append(id)
        add(.caption(id), id, .text, caption, style: .caption, paragraph: ParagraphAttributes(alignment: .left))
    }

    private func add(_ block: Block, to top: BlockID) {
        switch block {
        case .paragraph(let p):
            owned[top, default: []].append(p.id)
            add(.paragraph(p.id), p.id, .text, p.runs, style: p.style, list: p.list, paragraph: p.paragraph)
        case .code(let code):
            owned[top, default: []].append(code.id)
            add(.codeLanguage(code.id), code.id, .language, [TextRun(text: code.language ?? "")])
            add(.code(code.id), code.id, .text, [TextRun(text: code.text)])
        case .pullQuote(let quote):
            owned[top, default: []].append(quote.id)
            add(.pullQuote(quote.id), quote.id, .text, quote.runs, style: .pullQuote)
            add(.quoteAuthor(quote.id), quote.id, .author, quote.author, style: .caption,
                paragraph: ParagraphAttributes(alignment: .center))
        case .blockQuote(let quote):
            owned[top, default: []].append(quote.id)
            quote.children.forEach { add($0, to: top) }
        case .table(let table):
            owned[top, default: []].append(table.id)
            tables[table.id] = TableDrawing(block: table)
            for case .paragraph(let p) in table.rows.flatMap({ $0.cells }).flatMap(\.blocks) { add(.paragraph(p), to: top) }
        case .buttonRow(let row):
            owned[top, default: []].append(row.id)
            buttonRows[row.id] = row
        case .media, .details:
            break
        }
    }

    func preview(_ id: BlockID, _ runs: [TextRun]) -> BlockField {
        let text = runs.map(\.text).joined()
        if let field = previews[id], field.layout.attributedString.string == text { return field }
        let field = BlockField(ref: .paragraph(id), text: NSAttributedString(
            string: text, attributes: BlockQuoteBox.previewAttributes(mapper: mapper)))
        previews[id] = field
        return field
    }

    private func probe(_ paragraph: ParagraphBlock) -> CGFloat {
        BlockLayout(attributedString: mapper.attributedString(for: paragraph), width: 100_000).boundingHeight
    }

    private func line(_ field: BlockField) -> CGFloat {
        let key = LineKey(style: field.style, multiple: field.paragraph.lineHeightMultiple,
                          before: field.paragraph.paragraphSpacingBefore, after: field.paragraph.paragraphSpacingAfter)
        if let height = lineHeights[key] { return height }
        let height = probe(ParagraphBlock(id: BlockID.generate(), style: field.style, paragraph: field.paragraph,
                                          list: field.list, runs: [TextRun(text: "x")]))
        lineHeights[key] = height
        return height
    }

    private func field(_ text: RustBlockEditor.Text) -> BlockField? {
        switch text.part {
        case let .paragraph(indent, alignment, bold):
            let field = fields[Slot(id: text.id, field: .text)]
            field?.display(alignment: alignment, indent: indent, bold: bold, styleSheet: mapper.styleSheet)
            return field
        case .codeLanguage: return fields[Slot(id: text.id, field: .language)]
        case .author: return fields[Slot(id: text.id, field: .author)]
        case let .preview(runs): return preview(text.id, runs)
        case .code, .pullQuote, .caption: return fields[Slot(id: text.id, field: .text)]
        }
    }

    private func layout(_ text: RustBlockEditor.Text, width: CGFloat) -> BlockLayout? {
        let layout = field(text)?.layout
        layout?.setWidth(max(width, 1))
        return layout
    }
}

@available(macOS 12, *)
extension RustBlockPage: RustBlockMeasure {
    func height(of text: RustBlockEditor.Text, width: CGFloat) -> CGFloat {
        layout(text, width: width)?.boundingHeight ?? 0
    }

    func lineHeight(of text: RustBlockEditor.Text) -> CGFloat {
        let styles = mapper.styleSheet
        switch text.part {
        case .paragraph: return field(text).map(line) ?? 0
        case .caption: return probe(ParagraphBlock(id: BlockID.generate(), style: .caption, runs: [TextRun(text: "x")]))
        case .codeLanguage: return StyleSheet.codeLanguageFont.editorLineHeight
        case .code: return StyleSheet.codeFont.editorLineHeight
        case .preview: return styles.font(for: .body, attributes: .plain).editorLineHeight
        case .pullQuote: return styles.font(for: .pullQuote, attributes: CharacterAttributes()).editorLineHeight
        case .author: return authorFont.editorLineHeight
        }
    }

    func widestLine(of text: RustBlockEditor.Text, width: CGFloat) -> CGFloat {
        layout(text, width: width)?.maxSelectionWidth ?? 0
    }

    func closestOffset(in text: RustBlockEditor.Text, width: CGFloat, to point: CGPoint) -> Int {
        layout(text, width: width)?.closestOffset(toPoint: point) ?? 0
    }

    func authorHintWidth() -> CGFloat { authorHint }

    func markerIndent(ordinal: Int, level: Int, style: ParagraphStyleName) -> CGFloat {
        let extra: [Int]? = RichEditorLoom.evaluate("rich.editor.block-decorations", "countExtraCharacters", [[[ordinal, level]]],
                                                    output: "extraCharacters")
        guard let count = extra?.first, count > 0 else { return 0 }
        let digit = digits[style] ?? LoomCoreTextBackend.Label("0", font: mapper.styleSheet.font(for: style, attributes: .plain)).size.width
        digits[style] = digit
        return CGFloat(count) * digit
    }

    func buttonStyle(_ button: ButtonRef) -> (isLink: Bool, badgeReserve: CGFloat) {
        (button.isLink, richTextButtonBadgeReserve(button))
    }

    func buttonFit(_ button: ButtonRef, width: CGFloat, padding: CGFloat) -> (width: CGFloat, truncated: Bool) {
        let attachment = mapper.buttonAttachment(button: button, isBlockPill: true, maxWidth: width, horizontalPadding: padding)
        return (attachment.size.width, attachment.isTruncated)
    }

    func mosaicBottom(mediaIDs: [String], width: CGFloat) -> CGFloat? {
        mosaic?(mediaIDs, width).lazy.map(\.maxY).max()
    }
}
