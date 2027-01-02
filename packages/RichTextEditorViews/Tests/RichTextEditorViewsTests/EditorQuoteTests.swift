import RichTextEditorCore
@testable import RichTextEditorViews
import Testing

@MainActor
struct EditorQuoteTests {
    @Test(arguments: [["first 😀 line\nsecond line"], ["first 😀 line", "second line"]], [(3, 3), (13, 13), (20, 20), (25, 25), (6, 20), (20, 6)])
    func blockChangesKeepTheCaretAndTheSelectionInTheText(blocks: [String], selection: (Int, Int)) {
        guard #available(macOS 12, *) else { return }
        let quote = DocumentCanvasSession.wrapInBlockQuote, code = DocumentCanvasSession.makeCodeBlock, pull = DocumentCanvasSession.makePullQuote
        for (changes, returnToText) in [([quote], false), ([code], false), ([pull], false), ([quote, quote], true), ([code, code], false), ([pull, pull], false)] {
            let canvas = makeCanvas(blocks.enumerated().map { para("\($0.offset)", $0.element) } + [para("end", "Next")])
            func position(_ offset: Int) -> Int { blocks.count == 2 && offset > 13 ? canvas.boxes[1].start + offset - 14 : canvas.boxes[0].start + offset }
            canvas.selectedGlobalRange = (position(selection.0), position(selection.1))
            let selected = canvas.selectedText().filter { $0 != "\n" }
            for change in changes {
                let before = canvas.selectedGlobalRange
                change(canvas)()
                #expect(canvas.performCommand("undo:"))
                #expect(canvas.selectedGlobalRange == before)
                #expect(canvas.selectedText().filter { $0 != "\n" } == selected)
                #expect(canvas.performCommand("redo:"))
                #expect(canvas.selectedText().filter { $0 != "\n" } == selected && (canvas.anchor < canvas.head) == (selection.0 < selection.1))
            }
            if returnToText {
                for _ in changes { #expect(canvas.performCommand("undo:")) }
                #expect(canvas.selectedGlobalRange == (position(selection.0), position(selection.1)))
                #expect(canvas.selectedText().filter { $0 != "\n" } == selected)
            }
            guard selected.isEmpty else { continue }
            canvas.commitText("|")
            var expected = "first 😀 line\nsecond line\nNext"
            expected.insert("|", at: String.Index(utf16Offset: selection.0, in: expected))
            #expect(canvas.allLeafRegions().map(\.layout.attributedString.string).filter { !$0.isEmpty }.joined(separator: "\n") == expected)
        }
    }

    @Test(arguments: ["blockQuote:", "pullQuote:", "codeBlock:"])
    func aQuoteMenuChoiceIsOneUndoStep(_ command: String) throws {
        guard #available(macOS 12, *) else { return }
        let code = codeBlock("c", "Hello")
        let pull = Block.pullQuote(PullQuote(id: BlockID("q"), runs: [TextRun(text: "Hello")]))
        for original in [para("p", "Hello"), code, pull] {
            let canvas = makeCanvas([original])
            let body = try #require(canvas.allLeafRegions().first { $0.layout.attributedString.string == "Hello" })
            let caret = body.globalStart + 1
            canvas.setCaret(global: caret)
            #expect(canvas.performCommand(command))
            let after = canvas.currentBlocks()
            switch (command, after.first) {
            case ("blockQuote:", .blockQuote(let quote)):
                guard case .paragraph(let text)? = quote.children.first else { Issue.record("Missing quoted text"); return }
                #expect(text.text == "Hello")
            case ("pullQuote:", .paragraph(let text)) where original == pull: #expect(text.text == "Hello")
            case ("pullQuote:", .pullQuote(let text)) where original != pull: #expect(text.text == "Hello")
            case ("codeBlock:", .code(let text)): #expect(text.text == "Hello")
            default: Issue.record("Unexpected quote menu result")
            }
            if original == code && command == "codeBlock:" {
                #expect(after == [code] && canvas.allowsCommand(named: "undo:") == false)
            } else {
                #expect(canvas.performCommand("undo:"))
                #expect(canvas.currentBlocks() == [original] && canvas.selectedGlobalRange == (caret, caret))
                #expect(canvas.allowsCommand(named: "undo:") == false)
                #expect(canvas.performCommand("redo:"))
                #expect(canvas.currentBlocks() == after)
            }
        }
    }

    @Test(arguments: ["", "first 😀 line\nsecond line"])
    func backspaceUnwrapsOnlyParagraphAtItsStart(text: String) throws {
        guard #available(macOS 12, *) else { return }
        let quote = Block.blockQuote(BlockQuote(id: BlockID("q"), children: [para("p", text)]))
        let canvas = makeCanvas([quote, para("end", "Next")])
        let start = try #require(region(canvas, .paragraph(BlockID("p")))).globalStart
        canvas.setCaret(global: start)
        canvas.performDeleteBackward()
        #expect(canvas.currentParagraphs().map(\.text) == [text, "Next"])
        #expect(canvas.selectedGlobalRange == (start - 1, start - 1))
        #expect(canvas.performCommand("undo:"))
        #expect(canvas.currentBlocks().first == quote && canvas.selectedGlobalRange == (start, start))
        #expect(canvas.performCommand("redo:"))
        #expect(canvas.currentParagraphs().map(\.text) == [text, "Next"] && canvas.selectedGlobalRange == (start - 1, start - 1))
    }

    @Test func typingLaysAQuoteOutOnceAndOnlyForItsOwnText() throws {
        guard #available(macOS 12, *) else { return }
        let content = BlockQuote(id: BlockID("q"), children: [para("b", "Two"), para("c", "Three")], collapsed: false)
        let canvas = makeCanvas([para("a", "One"), .blockQuote(content), para("d", "Next")])
        let marked = try #require(region(canvas, .paragraph(BlockID("c"))))
        let width = marked.layout.flow.width
        #expect(width > 1)
        for id in ["a", "d", "b", "c"] {
            let edited = try #require(region(canvas, .paragraph(BlockID(id))))
            marked.layout.setWidth(1)
            canvas.setCaret(global: edited.globalStart)
            canvas.commitText("x")
            #expect(marked.layout.flow.width == (id == "c" ? width : 1))
            marked.layout.setWidth(1)
            canvas.layoutSubtreeIfNeeded()
            #expect(marked.layout.flow.width == 1)
        }
        canvas.frame.size.width += 100
        canvas.layoutSubtreeIfNeeded()
        #expect(Double(marked.layout.flow.width) == Double(width + 100))
    }
}
