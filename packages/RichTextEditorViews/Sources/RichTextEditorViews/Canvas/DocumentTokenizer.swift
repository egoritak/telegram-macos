import Foundation
import LoomCore
import PlatformServices

@available(macOS 12, *)
final class DocumentTokenizer {
    private unowned let canvas: DocumentEditor
    var system = LoomSystem.current
    init(canvas: DocumentEditor) { self.canvas = canvas }

    func wordBoundary(fromGlobal pos0: Int, forward fwd: Bool) -> Int? {
        guard let (region, local) = canvas.leafRegion(containingGlobal: canvas.clampGlobal(pos0)) else { return nil }
        let string = region.layout.attributedString.string
        if fwd, system == .windows {
            guard local < region.length else { return nil }
            return region.globalStart + LoomTextEdit(string, multiline: true).dictionaryWord(from: local, forward: true, on: system)
        }
        let text = string as NSString
        let words = text.wordRanges(in: NSRange(location: 0, length: text.length))
        let offset = fwd ? words.first { NSMaxRange($0) > local }.map { NSMaxRange($0) } : words.last { $0.location < local }?.location
        return offset.map { region.globalStart + $0 }
    }

    func lineBoundary(fromGlobal pos0: Int, forward fwd: Bool) -> Int? {
        guard let (region, local) = canvas.leafRegion(containingGlobal: canvas.clampGlobal(pos0)) else { return nil }
        let offset = region.layout.visualLineBoundary(atOffset: local, forward: fwd)
        let boundary = region.globalStart + offset
        return offset < region.length ? region.characterRange(at: boundary).location : boundary
    }

    func wordRange(atGlobal pos: Int) -> (Int, Int)? {
        guard let (region, local) = canvas.leafRegion(containingGlobal: canvas.clampGlobal(pos)) else { return nil }
        let text = region.layout.attributedString.string as NSString
        let words = text.wordRanges(in: NSRange(location: 0, length: text.length))
        guard let word = words.first(where: { local >= $0.location && local <= NSMaxRange($0) }) else { return nil }
        return (region.globalStart + word.location, region.globalStart + NSMaxRange(word))
    }

    func paragraphRange(atGlobal pos: Int) -> (Int, Int)? {
        canvas.leafRegion(containingGlobal: canvas.clampGlobal(pos)).map { ($0.region.globalStart, $0.region.globalStart + $0.region.length) }
    }
}
