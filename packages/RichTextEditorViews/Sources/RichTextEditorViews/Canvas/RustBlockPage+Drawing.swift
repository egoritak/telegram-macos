import Colors; import Foundation; import LoomApp; import LoomCore; import LoomUI; import PlatformServices
import RichTextEditorCore

@available(macOS 12, *)
extension RustBlockEditor.Placed {
    func at(_ offset: CGPoint) -> CGPoint { CGPoint(x: frame.minX + offset.x, y: frame.minY + offset.y) }

    func visibleRect(columns: [(left: CGFloat, width: CGFloat)], border: CGFloat) -> CGRect? {
        gridWidth(columns, border) > frame.width ? frame : nil
    }

    func gridWidth(_ columns: [(left: CGFloat, width: CGFloat)], _ border: CGFloat) -> CGFloat {
        columns.reduce(border) { $0 + $1.width + border }
    }
}

@available(macOS 12, *)
extension RustBlockPage {
    typealias Placed = RustBlockEditor.Placed

    private static func nested(_ blocks: ArraySlice<Placed>) -> [(block: Placed, inside: ArraySlice<Placed>)] {
        var rest = blocks, result: [(block: Placed, inside: ArraySlice<Placed>)] = []
        while let block = rest.popFirst() {
            let inside = rest.prefix { $0.start < block.start + block.size }
            rest = rest.dropFirst(inside.count)
            result.append((block, inside))
        }
        return result
    }

    private var quoteOrigin: CGPoint { CGPoint(x: BlockMetrics.shared["quoteLeading"], y: BlockBox.defaultVerticalInset) }

    func regions(_ blocks: [Placed]) -> [LeafTextRegion] {
        blocks.flatMap { block -> [LeafTextRegion] in
            func region(_ field: RustBlockEditor.Field, _ offset: CGPoint, _ start: Int) -> [LeafTextRegion] {
                guard let found = fields[Slot(id: block.id, field: field)] else { return [] }
                return [LeafTextRegion(layout: found.layout, globalStart: start, length: found.layout.length,
                                       ref: found.ref, canvasOrigin: block.at(offset))]
            }
            func length(_ field: RustBlockEditor.Field) -> Int { fields[Slot(id: block.id, field: field)]?.layout.length ?? 0 }
            switch block.content {
            case let .paragraph(textY, _, _):
                return region(.text, CGPoint(x: 0, y: textY), block.start)
            case let .code(language, text, _):
                return region(.language, language, block.start + 1) + region(.text, text, block.start + length(.language) + 3)
            case let .pullQuote(text, author, _, _, _):
                return region(.text, text, block.start) + (author.map { region(.author, $0, block.start + length(.text) + 2) } ?? [])
            case let .media(_, caption, _):
                return region(.text, caption, block.start + 2)
            case .quote, .folded, .table, .buttons, .hidden:
                return []
            }
        }
    }

    func paint(_ blocks: [Placed], in viewport: CGRect, theme: LoomTheme) -> [LoomContextPaint] {
        Self.nested(blocks[...]).compactMap { block, inside in
            let frame = block.frame
            guard frame.maxY >= viewport.minY, frame.minY <= viewport.maxY else { return nil }
            return .culled(CGRect(x: viewport.minX, y: frame.minY, width: viewport.width, height: frame.height),
                           paint(block, inside, theme: theme))
        }
    }

    private func paint(_ block: Placed, _ inside: ArraySlice<Placed>, theme: LoomTheme) -> [LoomContextPaint] {
        func children() -> [LoomContextPaint] { Self.nested(inside).flatMap { paint($0.block, $0.inside, theme: theme) } }
        switch block.content {
        case .paragraph, .code, .pullQuote, .media:
            return regions([block]).map { $0.layout.textPaint(at: $0.canvasOrigin) }
        case .quote:
            return children()
        case let .folded(runs, height, width):
            let origin = block.at(quoteOrigin)
            let layout = preview(block.id, runs).layout
            layout.setWidth(max(width, 1))
            return [.clipped(.rect(CGRect(origin: origin, size: CGSize(width: width, height: height))), [layout.textPaint(at: origin)])]
        case let .table(border, scrollX, columns, rows):
            return tablePaint(block, border: border, scrollX: scrollX, columns: columns, rows: rows, cells: children(), theme: theme)
        case let .buttons(pills, menu):
            return buttonPaint(block, pills: pills, menu: menu)
        case .hidden:
            return []
        }
    }

    private func tablePaint(_ block: Placed, border: CGFloat, scrollX: CGFloat, columns: [(left: CGFloat, width: CGFloat)],
                            rows: [CGFloat], cells: [LoomContextPaint], theme: LoomTheme) -> [LoomContextPaint] {
        guard let table = tables[block.id] else { return cells }
        let fills = table.block.rows.enumerated().flatMap { row, line in
            line.cells.enumerated().compactMap { column, cell in cell.background.map { DocumentTableFrame.Cell(row: row, column: column, color: $0.hex) } }
        }
        var frame = DocumentTableFrame(border: border, columns: columns.map(\.width), rows: rows, cells: fills)
        let height = border + rows.reduce(0) { $0 + $1 + border }
        let size = CGSize(width: ceil(block.gridWidth(columns, border)) + 1, height: ceil(height) + 1)
        let place = CGAffineTransform(translationX: block.frame.minX - scrollX, y: block.frame.minY)
        var content: [LoomContextPaint] = [.transformed(place, [table.under.prepare(frame, size: size, theme: theme)])]
        content.append(contentsOf: cells)
        if border > 0 {
            frame.over = true
            content.append(.transformed(place, [table.over.prepare(frame, size: size, theme: theme)]))
        }
        return block.visibleRect(columns: columns, border: border).map { [.clipped(.rect($0), content)] } ?? content
    }

    private func attachment(_ button: ButtonRef, width: CGFloat) -> ButtonTextAttachment {
        let reserve = richTextButtonBadgeReserve(button), smallest = BlockMetrics.shared["buttonMinimumPadding"]
        func fit(_ padding: CGFloat) -> ButtonTextAttachment {
            mapper.buttonAttachment(button: button, isBlockPill: true, maxWidth: max(0, width - 2 * max(0, reserve - padding)),
                                    horizontalPadding: padding)
        }
        let padding = button.isLink ? 0 : BlockMetrics.shared["buttonPadding"]
        let first = fit(padding)
        return first.isTruncated && smallest < padding ? fit(smallest) : first
    }

    private func attachments(_ row: ButtonRowBlock, frames: [CGRect], width: CGFloat) -> [ButtonTextAttachment] {
        if let kept = pills[row.id], kept.width == width { return kept.attachments }
        let made = zip(row.buttons, frames).map { attachment($0, width: row.alignment == .justify ? $1.width : width) }
        pills[row.id] = (width, made)
        return made
    }

    private func buttonPaint(_ block: Placed, pills frames: [CGRect], menu: CGRect?) -> [LoomContextPaint] {
        guard let row = buttonRows[block.id] else { return [] }
        let reserve = menu.map { $0.width + BlockMetrics.shared["buttonSpacing"] } ?? 0
        var result: [LoomContextPaint] = []
        for (index, attachment) in attachments(row, frames: frames, width: max(0, block.frame.width - reserve)).enumerated() {
            guard frames.indices.contains(index), frames[index].width > 0, frames[index].height > 0 else { continue }
            let pill = frames[index].offsetBy(dx: block.frame.minX, dy: block.frame.minY)
            let radius = pill.height / 2.0
            let capsule = LoomContextCanvas.Shape.path(.init(roundedRect: pill, cornerWidth: radius, cornerHeight: radius, transform: nil))
            var pillPaint: [LoomContextPaint] = [.fill(capsule, .coreGraphics(attachment.colors.fill.cgColor))]
            if !attachment.label.string.isEmpty {
                let inkWidth = attachment.size.width - attachment.horizontalPadding * 2.0
                let x = pill.minX + max(attachment.horizontalPadding, (pill.width - inkWidth) / 2.0)
                let y = pill.minY + max(0, (pill.height - attachment.label.size.height) / 2.0)
                pillPaint.append(.clipped(capsule, [.text(LoomContextText(attachment.label, at: CGPoint(x: x, y: y)))]))
            }
            result.append(.isolated(pillPaint))
            if let badge = RichTextEditorButtonBadges.provider?(row.buttons[index]),
               let badgePaint = badgePaint(badge, forPill: pill, labelColor: attachment.colors.label.cgColor) {
                result.append(badgePaint)
            }
        }
        if let menu, let circle = menuPaint(menu.offsetBy(dx: block.frame.minX, dy: block.frame.minY)) { result.append(circle) }
        return result
    }

    private func badgePaint(_ mask: LoomPixelImage, forPill pill: CGRect, labelColor: LoomColor) -> LoomContextPaint? {
        let iconSize = mask.pointSize(scale: System.backingScale)
        guard iconSize.width > 0, iconSize.height > 0 else { return nil }
        let hInset = max(5.0, (pill.height * 0.3).rounded())
        let vInset = max(4.0, (pill.height * 0.2).rounded())
        let rect = CGRect(x: pill.maxX - iconSize.width - hInset, y: pill.minY + vInset,
                          width: iconSize.width, height: iconSize.height)
        return .imageMask(mask, rect, .coreGraphics(labelColor))
    }

    private func menuPaint(_ rect: CGRect) -> LoomContextPaint? {
        guard rect.width > 2, rect.height > 2 else { return nil }
        let tint = mapper.appearance.linkColor
        let circle = rect.insetBy(dx: 1.0, dy: 1.0)
        let line = LoomContextPaint.Line(width: 1.0, dash: [4.0, 3.0])
        let stroke = LoomContextPaint.stroke(.ellipse(circle), .coreGraphics(tint.withAlphaComponent(0.5).cgColor), line)
        let dotRadius: CGFloat = 1.75
        let gap: CGFloat = 5.0
        let dots = [-gap, 0, gap].map { (offset: CGFloat) -> LoomContextPaint in
            let dot = CGRect(x: circle.midX + offset - dotRadius, y: circle.midY - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
            return LoomContextPaint.fill(.ellipse(dot), .coreGraphics(tint.cgColor))
        }
        return .isolated([stroke] + dots)
    }

    func decorations(_ layout: RustBlockEditor.Layout, in viewport: CGRect, dark: Bool, theme: inout LoomTheme)
        -> (quotes: DocumentDecorations, code: DocumentDecorations, marks: DocumentDecorations, hints: DocumentDecorations) {
        var quotes = DocumentDecorations(layer: "quotes"), code = DocumentDecorations(layer: "code", dark: dark)
        var marks = DocumentDecorations(layer: "marks"), hints = DocumentDecorations(layer: "hints")
        func entry(_ block: Placed, _ kind: String) -> DocumentDecorations.Block {
            .init(id: block.id.rawValue, kind: kind, frame: DocumentFrame(block.frame))
        }
        func length(_ block: Placed, _ field: RustBlockEditor.Field) -> Int { fields[Slot(id: block.id, field: field)]?.layout.length ?? 0 }
        func collect(_ block: Placed, _ inside: ArraySlice<Placed>, top: Bool, clip: CGRect?) {
            var clipped = clip
            switch block.content {
            case .quote, .folded:
                var next = entry(block, "quote")
                next.clip = clip.map(DocumentFrame.init)
                let line = mapper.styleSheet.font(for: .body, attributes: .plain).editorLineHeight
                if case let .quote(content) = block.content {
                    next.quote = .init(collapsed: false, content: content, line: line)
                } else {
                    next.quote = .init(collapsed: true, content: 0, line: line)
                }
                quotes.blocks.append(next)
                marks.blocks.append(next)
            case .code(let language, _, _):
                code.blocks.append(entry(block, "code"))
                theme.nativeFonts["captionBlockHeader"] = StyleSheet.codeLanguageFont
                let origin = block.at(language)
                hints.hints.append(.init(text: RichTextEditorView.localize("RichTextEditor.Placeholder.CodeLanguage", "Language"),
                                         font: "captionBlockHeader", x: origin.x, y: origin.y, length: length(block, .language),
                                         clip: clip.map(DocumentFrame.init)))
            case let .pullQuote(_, author, height, pill, width):
                if top {
                    var next = entry(block, "pullQuote")
                    next.pullQuote = .init(height: height, content: pill)
                    quotes.blocks.append(next)
                }
                guard let author else { break }
                theme.nativeFonts["author"] = authorFont
                let origin = block.at(author), written = length(block, .author)
                let rect = CGRect(origin: origin, size: CGSize(width: width, height: written == 0 ? authorFont.editorLineHeight : 0))
                hints.hints.append(.init(text: quoteAuthorPlaceholderText, font: "author",
                                         x: rect.minX + max(0, rect.width - authorHint) / 2, y: rect.minY, length: written,
                                         ownerLength: length(block, .text), clip: DocumentFrame(clip?.intersection(rect) ?? rect)))
            case let .table(border, _, columns, _):
                clipped = clip ?? block.visibleRect(columns: columns, border: border)
            case .paragraph, .buttons, .media, .hidden:
                break
            }
            Self.nested(inside).forEach { collect($0.block, $0.inside, top: false, clip: clipped) }
        }
        for (index, (block, inside)) in Self.nested(layout.blocks[...]).enumerated() {
            guard block.frame.maxY >= viewport.minY, block.frame.minY <= viewport.maxY else { continue }
            guard case let .paragraph(textY, _, _) = block.content else {
                collect(block, inside, top: true, clip: nil)
                continue
            }
            guard let field = fields[Slot(id: block.id, field: .text)], let list = field.list, layout.ordinals.indices.contains(index) else { continue }
            let font = mapper.styleSheet.font(for: field.style, attributes: .plain), name = "marker-\(field.style.rawValue)"
            theme.nativeFonts[name] = font
            var next = entry(block, "marker")
            next.marker = .init(
                kind: list.marker.rawValue, level: list.level, ordinal: layout.ordinals[index], checked: list.checked == true,
                font: name, inset: textY, baseline: field.layout.firstLineBaselineFromTop,
                multiple: mapper.styleSheet.paragraphStyle(for: field.style, attributes: field.paragraph, list: list).lineHeightMultiple,
                ascent: font.ascender, descent: font.descender, cap: font.capHeight, step: StyleSheet.listIndentStep,
                box: StyleSheet.checkboxSize)
            marks.blocks.append(next)
        }
        return (quotes, code, marks, hints)
    }
}

private extension RGBAColor {
    var hex: String {
        "#" + [red, green, blue, alpha].map { String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded())) }.joined()
    }
}
