import Foundation
import PlatformServices
import RichTextEditorCore

@available(macOS 12, *)
enum PendingFormatToggle { case bold, italic, strikethrough, underline, inlineCode, spoiler }

@available(macOS 12, *)
public class DocumentEditor {
    private(set) var root: RustBlockPage
    private(set) var placement = RustBlockEditor.Layout(height: 0, ordinals: [], blocks: [])
    private(set) var order: [BlockID] = []
    private var needsMetrics = true
    var boxes: [RustBlockEditor.Placed] { placement.blocks }
    var mapper: AttributedStringMapper { root.mapper }

    var explicitAccessibilityLabel: String?

    public var editorAppearance: EditorAppearance = .default {
        didSet {
            let paletteToken = richTextSyntaxPaletteToken(editorAppearance)
            guard editorAppearance != oldValue || syntaxHighlightPaletteToken != paletteToken else { return }
            root.restyle(AttributedStringMapper(styleSheet: mapper.styleSheet, appearance: editorAppearance, emojiScale: mapper.emojiScale))
            syntaxHighlightPaletteToken = paletteToken
            needsMetrics = true
            reapplyCachedSyntaxHighlights()
            scheduleSyntaxHighlightPass()
            needsLayout = true
            appearanceDidChange()
            needsDisplay = true
        }
    }

    var onContentSizeChange: (() -> Void)?

    public var onReturnKey: (() -> Bool)?

    private(set) var editor: RustBlockEditor?
    public var hasOpenDocument: Bool { editor != nil }
    private(set) var anchor = 0
    private(set) var head = 0
    private(set) var marked: NSRange?
    private(set) var typing: CharacterAttributes?
    var verticalGoal: CGFloat?

    var documentHasSpoilers = false
    public var mediaGroupMosaic: ((_ mediaIDs: [String], _ width: CGFloat) -> [CGRect])? {
        get { root.mosaic }
        set { root.mosaic = newValue }
    }
    private(set) var selectedCollageTile: (group: BlockID, index: Int)?

    var lastLayoutWidth: CGFloat = 0
    var effectiveWidth: CGFloat { lastLayoutWidth > 0 ? lastLayoutWidth : (hostWidth > 0 ? hostWidth : 320) }

    private(set) var documentSize = 0
    public var hasSelection: Bool { anchor != head }
    public var hasStructuralTableSelection: Bool { tableSelection != nil }
    var selFrom: Int { min(anchor, head) }
    var selTo: Int { max(anchor, head) }

    private(set) var tableSelection: (table: BlockID, kind: TableStructuralSelection)?
    var pasteboard: TextPasteboard = PlatformPasteboardAdapter()
    lazy var tokenizer = DocumentTokenizer(canvas: self)
    var contentMargin: CGFloat = BlockMetrics.pageMargin {
        didSet { guard oldValue != contentMargin else { return }; needsMetrics = true; needsLayout = true }
    }

    public var hostPasteFragmentProvider: (() -> [UInt8]?)?
    public var withPasteContext: ((() -> Void) -> Void)?
    public var hostPasteFallback: (() -> Void)?

    var isCollapsedTextCaret: Bool { tableSelection == nil && !hasSelection }
    public var onSelectionOrFormatChange: (() -> Void)?
    var onCaretMoved: (() -> Void)?

    var syntaxHighlighter: ((String, String, @escaping ([RichTextSyntaxToken]?) -> Void) -> Void)?
    var syntaxHighlightCache: [CodeHighlightSpec: CachedSyntaxHighlight] = [:]
    var inFlightSyntaxHighlightSpecs: [CodeHighlightSpec: String] = [:]
    var syntaxHighlightPaletteToken: String = richTextSyntaxPaletteToken(.default)
    var syntaxHighlightDebounceInterval: TimeInterval = 0.3
    var pendingSyntaxHighlightWork: DispatchWorkItem?
    var codeHighlightRepaintCount: Int = 0
    public var buttonEditRequested: ((_ button: ButtonRef, _ isBlockPill: Bool, _ completion: @escaping (ButtonRef?) -> Void) -> Void)? {
        didSet { needsLayout = true }
    }

    init(mapper: AttributedStringMapper = AttributedStringMapper()) {
        root = RustBlockPage(mapper: mapper)
        self.editorAppearance = mapper.appearance
    }

    var hostWidth: CGFloat { 0 }
    var needsLayout = false
    var needsDisplay = false
    func appearanceDidChange() {}
    func takeFocus() {}
    func discardMarkedText() {}
    func selectionWillBeReported() {}
    func postAccessibilitySelectionChanged() {}
    func postAccessibilityValueChanged() {}
    func dropHostedMedia(_ block: String, tile: Int?, controls: Bool) {}
    func syncHostedMedia() {}

    func recomputeDocumentHasSpoilers() {
        documentHasSpoilers = root.fields.values.contains { $0.layout.hasSpoilers }
    }

    func layoutBlocks() -> CGFloat {
        if hostWidth > 0 { lastLayoutWidth = hostWidth }
        let metrics = needsMetrics ? RustBlockPage.metrics(pageMargin: contentMargin) : nil
        if let page = editor?.layout(width: effectiveWidth, buttonMenu: buttonEditRequested != nil, metrics: metrics, measure: root) {
            placement = page
            documentSize = boxes.reduce(0) { max($0, $1.start + $1.size - 1) }
            needsMetrics = false
        }
        return placement.height
    }

    func clampGlobal(_ n: Int) -> Int { min(max(n, 0), documentSize) }

    private func autoScrollCaretTableIntoView() {
        guard let active = activeTable(), editor?.reveal(column: active.col, of: active.box.id) == true else { return }
        needsLayout = true
        needsDisplay = true
    }

    func currentCaretRect() -> CGRect { caretRect(forGlobal: head) }

    func setBlocks(_ blocks: [Block], width: CGFloat) {
        setModelBlocks(blocks.map { .core($0) }, width: width)
    }

    func setModelBlocks(_ blocks: [CanvasModelBlock], width: CGFloat) {
        load(RustBlockEditor(blocks: blocks, direction: .auto), width: width)
    }

    @discardableResult
    func load(_ editor: RustBlockEditor?, width: CGFloat, preserveOnFailure: Bool = false) -> Bool {
        let initial = editor?.current()
        guard !preserveOnFailure || initial != nil else { return false }
        if width > 0 { lastLayoutWidth = width }
        if self.editor != nil {
            let page = RustBlockPage(mapper: mapper)
            page.mosaic = mediaGroupMosaic
            root = page
        }
        needsMetrics = true
        needsDisplay = true
        order = []
        placement = .init(height: 0, ordinals: [], blocks: [])
        documentSize = 0
        verticalGoal = nil
        guard let editor, let initial else {
            self.editor = nil
            anchor = 0
            head = 0
            typing = nil
            tableSelection = nil
            selectedCollageTile = nil
            documentHasSpoilers = false
            if marked != nil {
                marked = nil
                discardMarkedText()
            }
            needsLayout = true
            onContentSizeChange?()
            return false
        }
        self.editor = editor
        apply(initial, reporting: false)
        return true
    }

    func apply(_ reply: RustBlockEditor.Reply?, reporting: Bool = true, committing: Bool = false) {
        guard let reply else { return }
        root.apply(reply)
        if let ids = reply.order { order = ids }
        let moved = anchor != reply.anchor || head != reply.head
        let endedComposition = marked != nil && reply.marked == nil
        anchor = reply.anchor
        head = reply.head
        marked = reply.marked
        tableSelection = reply.tableSelection
        selectedCollageTile = reply.selectedTile
        typing = reply.typing
        if needsMetrics || reply.order != nil || !reply.changed.isEmpty || !reply.edits.isEmpty {
            recomputeDocumentHasSpoilers()
            scheduleSyntaxHighlightPass()
            invalidateIntrinsicContentSize()
            needsLayout = true
            if reporting { postAccessibilityValueChanged() }
        }
        if endedComposition && !committing { discardMarkedText() }
        if reporting { notifySelectionChanged(caretMoved: moved) }
    }

    func setOutgoingBlocks(_ blocks: [RichTextOutgoingBlock], width: CGFloat) {
        let model: [CanvasModelBlock] = blocks.compactMap { block in
            switch block {
            case .paragraph, .table, .code, .pullQuote, .blockQuote, .buttonRow:
                return block.coreBlock.map(CanvasModelBlock.core)
            case let .media(kind, mediaID, caption, spoiler):
                guard let k = MediaKind(rawValue: kind) else { return nil }
                return .media(MediaBlock(id: BlockID.generate(), kind: k, mediaID: mediaID, caption: caption, spoiler: spoiler))
            case let .mediaGroup(kind, mediaIDs, caption, spoilers):
                guard let k = MediaGroupKind(rawValue: kind) else { return nil }
                return .mediaGroup(MediaGroupBlock(id: BlockID.generate(), kind: k, mediaIDs: mediaIDs, caption: caption, spoilers: spoilers))
            }
        }
        setModelBlocks(model.isEmpty ? [.core(.paragraph(ParagraphBlock(id: BlockID.generate())))] : model, width: width)
    }

    func currentModelBlocks() -> [CanvasModelBlock] { editor?.document() ?? [] }

    func currentBlocks() -> [Block] {
        currentModelBlocks().compactMap { if case .core(let block) = $0 { return block }; return nil }
    }

    public func outgoingBlocks() -> [RichTextOutgoingBlock] {
        currentModelBlocks().compactMap { block in
            switch block {
            case .core(let core):
                return RichTextOutgoingBlock(core: core)
            case .media(let m):
                return .media(kind: m.kind.rawValue, mediaID: m.mediaID, caption: m.caption, spoiler: m.spoiler)
            case .mediaGroup(let g):
                return .mediaGroup(kind: g.kind.rawValue, mediaIDs: g.mediaIDs, caption: g.caption, spoilers: g.spoilers)
            }
        }
    }

    func allLeafRegions() -> [LeafTextRegion] { root.regions(boxes) }

    func forEachTextRange(from: Int, to: Int, _ visit: (LeafTextRegion, Range<Int>) -> Void) {
        guard from < to else { return }
        for region in allLeafRegions() {
            if let range = region.localRange(from: from, to: to) { visit(region, range) }
        }
    }

    func leafRegion(containingGlobal pos: Int) -> (region: LeafTextRegion, local: Int)? {
        guard let region = allLeafRegions().first(where: { pos >= $0.globalStart && pos <= $0.globalStart + $0.length }) else { return nil }
        return (region, pos - region.globalStart)
    }

    func setParagraphsWidthIfNeeded(_ width: CGFloat) {
        guard width > 0, abs(width - lastLayoutWidth) > 0.5 else { return }
        lastLayoutWidth = width
        needsLayout = true
    }

    func invalidateIntrinsicContentSize() {
        _ = layoutBlocks()
        onContentSizeChange?()
    }

    func selectionRects(globalFrom: Int, globalTo: Int) -> [CGRect] {
        var rects: [CGRect] = []
        forEachTextRange(from: globalFrom, to: globalTo) { r, range in
            for seg in r.layout.selectionRects(start: range.lowerBound, end: range.upperBound) {
                rects.append(seg.offsetBy(dx: r.canvasOrigin.x, dy: r.canvasOrigin.y))
            }
        }
        return rects
    }

    func closestGlobalPosition(to point: CGPoint) -> Int { editor?.closestPosition(to: point, measure: root) ?? head }

    func breakUndoCoalescing() { apply(editor?.endTyping(), reporting: false) }

    func setCaret(global pos: Int) { setSelection(from: pos, to: pos) }

    func setSelectionHead(global pos: Int) { setSelection(from: anchor, to: pos) }

    func setSelection(from: Int, to: Int) {
        apply(editor?.setSelection(anchor: clampGlobal(from), head: clampGlobal(to)))
    }

    var documentHeight: CGFloat { placement.height }

    func notifySelectionChanged(caretMoved: Bool = true) {
        verticalGoal = nil
        needsDisplay = true
        selectionWillBeReported()
        onSelectionOrFormatChange?()
        postAccessibilitySelectionChanged()
        if caretMoved {
            autoScrollCaretTableIntoView()
            onCaretMoved?()
        }
    }
}
