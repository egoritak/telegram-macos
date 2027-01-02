import Foundation
import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    private func forEachCodeField(_ body: (BlockID, CodeHighlightSpec?) -> Void) {
        for (slot, label) in root.fields where slot.field == .language {
            guard let code = root.fields[.init(id: slot.id, field: .text)] else { continue }
            let language = richTextNormalizedCodeLanguage(label.layout.attributedString.string)
            let text = code.layout.attributedString.string
            body(slot.id, language.map { CodeHighlightSpec(language: $0, text: text) })
        }
    }

    func scheduleSyntaxHighlightPass() {
        guard syntaxHighlighter != nil else { return }
        pendingSyntaxHighlightWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.pendingSyntaxHighlightWork = nil
            self?.runSyntaxHighlightPass()
        }
        pendingSyntaxHighlightWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + syntaxHighlightDebounceInterval, execute: work)
    }

    func runSyntaxHighlightPass() {
        guard let provider = syntaxHighlighter else { return }
        let paletteToken = syntaxHighlightPaletteToken

        var live: Set<CodeHighlightSpec> = []
        forEachCodeField { _, spec in
            if let spec, !spec.text.isEmpty { live.insert(spec) }
        }

        syntaxHighlightCache = syntaxHighlightCache.filter { live.contains($0.key) }
        inFlightSyntaxHighlightSpecs = inFlightSyntaxHighlightSpecs.filter { live.contains($0.key) }

        applySyntaxHighlightsToBoxes()

        for spec in live where syntaxHighlightCache[spec]?.paletteToken != paletteToken
                            && inFlightSyntaxHighlightSpecs[spec] != paletteToken {
            inFlightSyntaxHighlightSpecs[spec] = paletteToken
            provider(spec.language, spec.text) { [weak self] tokens in
                guard let self else { return }
                if self.inFlightSyntaxHighlightSpecs[spec] == paletteToken {
                    self.inFlightSyntaxHighlightSpecs[spec] = nil
                }
                guard paletteToken == self.syntaxHighlightPaletteToken, let tokens else { return }
                self.syntaxHighlightCache[spec] = CachedSyntaxHighlight(paletteToken: paletteToken, tokens: tokens)
                self.applySyntaxHighlightsToBoxes()
            }
        }
    }

    func applySyntaxHighlightsToBoxes() {
        forEachCodeField { id, spec in
            let tokens = spec.flatMap { syntaxHighlightCache[$0]?.tokens } ?? []
            guard root.highlight(tokens, in: id) else { return }
            needsDisplay = true
            codeHighlightRepaintCount += 1
        }
    }

    func reapplyCachedSyntaxHighlights() {
        guard !syntaxHighlightCache.isEmpty else { return }
        applySyntaxHighlightsToBoxes()
    }
}
