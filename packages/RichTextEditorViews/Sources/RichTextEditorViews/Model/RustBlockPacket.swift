import Foundation
import RichTextEditorCore
import TelegramRust

@available(macOS 12, *)
private let mediaKinds: [MediaKind] = [.file, .audio, .map, .image, .video]
@available(macOS 12, *)
private let groupKinds: [MediaGroupKind] = [.collage, .slideshow]

@available(macOS 12, *)
struct RustBlockWriter {
    private var body: [UInt8] = []
    private var listed: [CharacterAttributes] = []
    private var definitions: [UInt8] = []

    static let noSizes: [UInt8] = [0, 0, 0, 0]
    var written: [UInt8] { body }

    func packet(operation: UInt8, sizes: [UInt8] = noSizes) -> [UInt8] {
        var packet = [operation]
        packet.append(littleEndian: UInt32(listed.count))
        packet += definitions
        return packet + sizes + body
    }

    mutating func bytes(_ values: UInt8...) { body += values }
    mutating func flags(_ values: Bool...) { body += values.map { $0 ? 1 : 0 } }
    mutating func counts(_ values: Int...) { values.forEach { body.append(littleEndian: UInt32(clamping: $0)) } }
    mutating func numbers(_ values: Double...) { values.forEach { body.append(littleEndian: $0.bitPattern) } }
    mutating func text(_ value: String) { body.append(counted: value.utf8) }
    mutating func text(bytes: [UInt8]) { body.append(counted: bytes) }
    mutating func texts(_ values: [String]) { body.append(strings: values) }
    mutating func range(_ value: NSRange) { counts(value.location, value.length) }
    mutating func choice<Value: CaseIterable & Equatable>(_ value: Value) {
        bytes(UInt8(Value.allCases.distance(from: Value.allCases.startIndex, to: Value.allCases.firstIndex(of: value)!)))
    }
    mutating func media(_ kind: MediaKind) { bytes(UInt8(mediaKinds.firstIndex(of: kind)!)) }
    mutating func group(_ kind: MediaGroupKind) { bytes(UInt8(groupKinds.firstIndex(of: kind)!)) }

    mutating func list<Items: Collection>(_ items: Items, _ write: (inout Self, Items.Element) -> Void) {
        counts(items.count)
        for item in items { write(&self, item) }
    }

    mutating func option<Item>(_ item: Item?, _ write: (inout Self, Item) -> Void) {
        flags(item != nil)
        if let item { write(&self, item) }
    }

    mutating func color(_ color: RGBAColor) { numbers(color.red, color.green, color.blue, color.alpha) }

    mutating func button(_ button: ButtonRef) { mark(CharacterAttributes(button: button)) }

    mutating func mark(_ attributes: CharacterAttributes) { counts(index(attributes)) }

    private mutating func index(_ attributes: CharacterAttributes) -> Int {
        if attributes == .plain { return 0 }
        if let index = listed.firstIndex(of: attributes) { return index + 1 }
        attributes.button?.label.forEach { _ = index($0.attributes) }
        let written = body
        body = []
        define(attributes)
        definitions += body
        body = written
        listed.append(attributes)
        return listed.count
    }

    private mutating func define(_ mark: CharacterAttributes) {
        let styles = [mark.bold, mark.italic, mark.underline, mark.strikethrough, mark.inlineCode, mark.spoiler]
        bytes(styles.reversed().reduce(0) { $0 << 1 | ($1 ? 1 : 0) })
        option(mark.fontFamily) { $0.text($1) }
        option(mark.fontSize) { $0.numbers($1) }
        option(mark.foreground) { $0.color($1) }
        option(mark.highlight) { $0.color($1) }
        option(mark.link) { $0.text($1) }
        option(mark.baselineOffset) { $0.numbers($1) }
        if let emoji = mark.emoji {
            bytes(1)
            text(emoji.id)
            text(emoji.instanceID)
            option(emoji.altText) { $0.text($1) }
        } else if let formula = mark.formula {
            bytes(2)
            text(formula)
        } else if let button = mark.button {
            bytes(3)
            runs(button.label)
            switch button.action {
            case let .url(url): bytes(0); text(url)
            case let .copyText(copied): bytes(1); text(copied)
            case let .userProfile(peerId): bytes(2); body.append(littleEndian: peerId)
            case .disabled: bytes(3)
            case let .unsupported(kind, payload): bytes(4); text(kind); text(payload)
            }
            option(button.color) { $0.bytes(UInt8($1.rawValue)) }
            flags(button.isLink)
        } else {
            bytes(0)
        }
    }

    private mutating func runs(_ runs: [TextRun]) {
        list(runs) {
            $0.text($1.text)
            $0.mark($1.attributes)
        }
    }

    mutating func document(_ blocks: [CanvasModelBlock], direction: DocumentLayoutDirection) {
        choice(direction)
        self.blocks(blocks)
    }

    mutating func blocks(_ blocks: [CanvasModelBlock]) {
        list(blocks.filter { if case .core(.media) = $0 { false } else { true } }) { writer, block in
            switch block {
            case let .core(block):
                writer.block(block)
            case let .media(media):
                writer.text(media.id.rawValue)
                writer.bytes(7)
                writer.media(media.kind)
                writer.text(media.mediaID)
                writer.option(media.displayWidth) { $0.numbers(Double($1)) }
                writer.option(media.height) { $0.numbers(Double($1)) }
                writer.runs(media.caption)
                writer.flags(media.spoiler)
            case let .mediaGroup(group):
                writer.text(group.id.rawValue)
                writer.bytes(8)
                writer.group(group.kind)
                writer.texts(group.mediaIDs)
                writer.runs(group.caption)
                writer.list(group.spoilers) { $0.flags($1) }
            }
        }
    }

    private mutating func block(_ block: Block) {
        text(block.id.rawValue)
        switch block {
        case let .paragraph(paragraph):
            let format = paragraph.paragraph
            bytes(0)
            choice(paragraph.style)
            choice(format.alignment)
            numbers(format.firstLineIndent, format.headIndent, format.paragraphSpacingBefore, format.paragraphSpacingAfter,
                    format.lineHeightMultiple)
            option(paragraph.list) { writer, list in
                writer.choice(list.marker)
                writer.counts(list.level)
                writer.option(list.checked) { $0.flags($1) }
            }
            runs(paragraph.runs)
        case let .table(table):
            bytes(1)
            list(table.columns) { $0.numbers($1.width) }
            list(table.rows) { writer, row in
                writer.text(row.id.rawValue)
                writer.option(row.height) { $0.numbers($1) }
                writer.list(row.cells) { writer, cell in
                    writer.text(cell.id.rawValue)
                    writer.content(cell.blocks)
                    writer.option(cell.background) { $0.color($1) }
                    writer.choice(cell.horizontalAlignment)
                    writer.choice(cell.verticalAlignment)
                    writer.flags(cell.isHeader)
                    writer.counts(cell.colspan, cell.rowspan)
                }
            }
            flags(table.compact, table.bordered)
        case let .code(code):
            bytes(2)
            option(code.language) { $0.text($1) }
            runs(code.runs)
        case let .pullQuote(quote):
            bytes(3)
            runs(quote.runs)
            runs(quote.author)
        case let .blockQuote(quote):
            bytes(4)
            content(quote.children)
            flags(quote.collapsed)
        case let .details(details):
            bytes(5)
            runs(details.title)
            content(details.children)
            flags(details.expanded)
        case let .buttonRow(row):
            bytes(6)
            list(row.buttons) { $0.button($1) }
            bytes(UInt8(row.alignment.rawValue))
        case .media:
            break
        }
    }

    private mutating func content(_ blocks: [Block]) {
        list(blocks.filter { if case .media = $0 { false } else { true } }) { $0.block($1) }
    }
}

@available(macOS 12, *)
extension TelegramRustReader {
    var isAtEnd: Bool { offset == bytes.count }

    mutating func flag() -> Bool? { u8().map { $0 != 0 } }

    mutating func id() -> BlockID? { string().map { BlockID($0) } }

    mutating func choice<Value: CaseIterable>(_: Value.Type = Value.self) -> Value? {
        guard let index = u8(), Int(index) < Value.allCases.count else { return nil }
        return Value.allCases[Value.allCases.index(Value.allCases.startIndex, offsetBy: Int(index))]
    }

    private mutating func entry<Value>(of values: [Value]) -> Value? {
        u8().flatMap { Int($0) < values.count ? values[Int($0)] : nil }
    }

    mutating func list<Item>(_ read: (inout Self) -> Item?) -> [Item]? {
        guard let total = count() else { return nil }
        var items: [Item] = []
        for _ in 0 ..< total {
            guard let item = read(&self) else { return nil }
            items.append(item)
        }
        return items
    }

    mutating func option<Item>(_ read: (inout Self) -> Item?) -> Item?? {
        guard let holds = flag() else { return nil }
        guard holds else { return .some(nil) }
        return read(&self).map { .some($0) }
    }

    private mutating func color() -> RGBAColor? {
        guard let red = f64(), let green = f64(), let blue = f64(), let alpha = f64() else { return nil }
        return RGBAColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    mutating func attributes(_ marks: [UInt32: CharacterAttributes]) -> CharacterAttributes? {
        u32().flatMap { $0 == 0 ? .plain : marks[$0] }
    }

    mutating func runs(_ marks: [UInt32: CharacterAttributes]) -> [TextRun]? {
        list { reader in
            guard let text = reader.string(), let attributes = reader.attributes(marks) else { return nil }
            return TextRun(text: text, attributes: attributes)
        }
    }

    private mutating func definition(_ marks: [UInt32: CharacterAttributes]) -> CharacterAttributes? {
        guard let flags = u8(), let family = option({ $0.string() }), let size = option({ $0.f64() }),
              let foreground = option({ $0.color() }), let highlight = option({ $0.color() }),
              let link = option({ $0.string() }), let offset = option({ $0.f64() }), let atom = u8() else { return nil }
        var mark = CharacterAttributes(bold: flags & 1 != 0, italic: flags & 2 != 0, underline: flags & 4 != 0,
                                       strikethrough: flags & 8 != 0, inlineCode: flags & 16 != 0, fontFamily: family,
                                       fontSize: size, foreground: foreground, highlight: highlight, link: link,
                                       baselineOffset: offset, spoiler: flags & 32 != 0)
        switch atom {
        case 0:
            break
        case 1:
            guard let id = string(), let instance = string(), let alternative = option({ $0.string() }) else { return nil }
            mark.emoji = EmojiRef(id: id, instanceID: instance, altText: alternative)
        case 2:
            guard let formula = string() else { return nil }
            mark.formula = formula
        case 3:
            guard let label = runs(marks), let action = action(),
                  let color = option({ $0.u8().flatMap { ButtonColor(rawValue: Int32($0)) } }), let isLink = flag() else { return nil }
            mark.button = ButtonRef(label: label, action: action, color: color, isLink: isLink)
        default:
            return nil
        }
        return mark
    }

    private mutating func action() -> ButtonAction? {
        switch u8() {
        case 0: return string().map { .url($0) }
        case 1: return string().map { .copyText($0) }
        case 2: return u64().map { .userProfile(peerId: Int64(bitPattern: $0)) }
        case 3: return .disabled
        case 4:
            guard let kind = string(), let payload = string() else { return nil }
            return .unsupported(kind: kind, payload: payload)
        default: return nil
        }
    }

    mutating func blocks(_ marks: [UInt32: CharacterAttributes]) -> [CanvasModelBlock]? { list { $0.block(marks) } }

    private mutating func children(_ marks: [UInt32: CharacterAttributes]) -> [Block]? {
        list { reader in
            guard case let .core(block)? = reader.block(marks) else { return nil }
            return block
        }
    }

    private mutating func block(_ marks: [UInt32: CharacterAttributes]) -> CanvasModelBlock? {
        guard let id = id(), let kind = u8() else { return nil }
        switch kind {
        case 0:
            guard let style = choice(ParagraphStyleName.self), let alignment = choice(TextAlignment.self), let first = f64(),
                  let head = f64(), let before = f64(), let after = f64(), let height = f64(),
                  let membership = option({ reader -> ListMembership? in
                      guard let marker = reader.choice(ListMarker.self), let level = reader.count(),
                            let checked = reader.option({ $0.flag() }) else { return nil }
                      return ListMembership(marker: marker, level: level, checked: checked)
                  }), let runs = runs(marks) else { return nil }
            let format = ParagraphAttributes(alignment: alignment, firstLineIndent: first, headIndent: head,
                                             paragraphSpacingBefore: before, paragraphSpacingAfter: after,
                                             lineHeightMultiple: height)
            return .core(.paragraph(ParagraphBlock(id: id, style: style, paragraph: format, list: membership, runs: runs)))
        case 1:
            guard let widths = list({ $0.f64() }), let rows = list({ $0.row(marks) }), let compact = flag(),
                  let bordered = flag() else { return nil }
            return .core(.table(TableBlock(id: id, columns: widths.map { ColumnSpec(width: $0) }, rows: rows,
                                           compact: compact, bordered: bordered)))
        case 2:
            guard let language = option({ $0.string() }), let runs = runs(marks) else { return nil }
            return .core(.code(CodeBlock(id: id, language: language, runs: runs)))
        case 3:
            guard let quoted = runs(marks), let author = runs(marks) else { return nil }
            return .core(.pullQuote(PullQuote(id: id, runs: quoted, author: author)))
        case 4:
            guard let children = children(marks), let collapsed = flag() else { return nil }
            return .core(.blockQuote(BlockQuote(id: id, children: children, collapsed: collapsed)))
        case 5:
            guard let title = runs(marks), let children = children(marks), let expanded = flag() else { return nil }
            return .core(.details(DetailsBlock(id: id, title: title, children: children, expanded: expanded)))
        case 6:
            guard let buttons = list({ $0.attributes(marks)?.button }), let byte = u8(),
                  let alignment = ButtonRowAlignment(rawValue: Int32(byte)) else { return nil }
            return .core(.buttonRow(ButtonRowBlock(id: id, buttons: buttons, alignment: alignment)))
        case 7:
            guard let kind = entry(of: mediaKinds), let mediaID = string(), let width = option({ $0.f64() }),
                  let height = option({ $0.f64() }), let caption = runs(marks), let spoiler = flag() else { return nil }
            return .media(MediaBlock(id: id, kind: kind, mediaID: mediaID, displayWidth: width.map { CGFloat($0) },
                                     height: height.map { CGFloat($0) }, caption: caption, spoiler: spoiler))
        case 8:
            guard let kind = entry(of: groupKinds), let mediaIDs = list({ $0.string() }), let caption = runs(marks),
                  let spoilers = list({ $0.flag() }) else { return nil }
            return .mediaGroup(MediaGroupBlock(id: id, kind: kind, mediaIDs: mediaIDs, caption: caption, spoilers: spoilers))
        default:
            return nil
        }
    }

    private mutating func row(_ marks: [UInt32: CharacterAttributes]) -> Row? {
        guard let id = id(), let height = option({ $0.f64() }), let cells = list({ reader -> Cell? in
            guard let id = reader.id(), let blocks = reader.children(marks), let background = reader.option({ $0.color() }),
                  let alignment = reader.choice(TextAlignment.self), let vertical = reader.choice(VerticalAlignment.self),
                  let header = reader.flag(), let columns = reader.count(), let rows = reader.count() else { return nil }
            return Cell(id: id, blocks: blocks, background: background, horizontalAlignment: alignment,
                        verticalAlignment: vertical, isHeader: header, colspan: columns, rowspan: rows)
        }) else { return nil }
        return Row(id: id, height: height, cells: cells)
    }

    mutating func target(_ marks: [UInt32: CharacterAttributes]) -> RustBlockEditor.Target? {
        guard let id = id(), let field = u8().flatMap(RustBlockEditor.Field.init), let from = count(), let to = count(),
              let attributes = attributes(marks), let bold = flag(), let italic = flag() else { return nil }
        return RustBlockEditor.Target(id: id, field: field, from: from, to: to, attributes: attributes, shownBold: bold,
                                      shownItalic: italic)
    }

    mutating func reply(_ marks: inout [UInt32: CharacterAttributes]) -> RustBlockEditor.Reply? {
        guard let defined = count() else { return nil }
        for _ in 0 ..< defined {
            guard let number = u32(), let mark = definition(marks) else { return nil }
            marks[number] = mark
        }
        let known = marks
        guard let order = option({ $0.list { $0.id() } }), let changed = blocks(known),
              let edits = list({ reader -> RustBlockEditor.Edit? in
                  guard let path = reader.list({ $0.id() }), let field = reader.u8().flatMap(RustBlockEditor.Field.init),
                        let from = reader.count(), let to = reader.count(), let runs = reader.runs(known) else { return nil }
                  return RustBlockEditor.Edit(path: path, field: field, from: from, to: to, runs: runs)
              }), let anchor = count(), let head = count(),
              let marked = option({ reader -> NSRange? in
                  guard let start = reader.count(), let length = reader.count() else { return nil }
                  return NSRange(location: start, length: length)
              }),
              let selection = option({ reader -> (table: BlockID, kind: TableStructuralSelection)? in
                  guard let table = reader.id(), let isColumn = reader.flag(), let first = reader.count(),
                        let last = reader.count(), first <= last else { return nil }
                  return (table, isColumn ? .columns(first ... last) : .rows(first ... last))
              }),
              let tile = option({ reader -> (group: BlockID, index: Int)? in
                  guard let group = reader.id(), let index = reader.count() else { return nil }
                  return (group, index)
              }),
              let canUndo = flag(), let canRedo = flag(), let typing = option({ $0.attributes(known) }),
              let freed = list({ $0.u32() }) else { return nil }
        freed.forEach { marks[$0] = nil }
        return RustBlockEditor.Reply(order: order, changed: changed, edits: edits, anchor: anchor, head: head, marked: marked,
                                     tableSelection: selection, selectedTile: tile, canUndo: canUndo, canRedo: canRedo,
                                     typing: typing)
    }
}
