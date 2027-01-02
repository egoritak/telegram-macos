import Colors
import Foundation
import LoomCore
import PlatformServices
import XCTest
@testable import RichTextEditorViews
import RichTextEditorCore

@available(macOS 12, *)
final class CanvasMediaBlockTests: AppKitTestCase {
    private func seeded() -> (DocumentCanvasSession, TestWindow) {
        host(blocks: [para("p", "hello")])
    }

    private func modelCanvas(_ blocks: [CanvasModelBlock], width: CGFloat = 320) -> DocumentCanvasSession {
        let v = DocumentCanvasSession()
        v.mediaGroupMosaic = { ids, w in
            ids.enumerated().map { i, _ in CGRect(x: CGFloat(i % 2) * w / 2, y: CGFloat(i / 2) * 100, width: w / 2, height: 100) }
        }
        v.setModelBlocks(blocks, width: width)
        v.frame = CGRect(x: 0, y: 0, width: width, height: 600); v.layoutSubtreeIfNeeded()
        return v
    }

    private func media(_ v: DocumentCanvasSession) -> [RichTextEditorViews.MediaBlock] {
        v.currentModelBlocks().compactMap { if case .media(let single) = $0 { return single }; return nil }
    }

    func test_mediaKindsBleedTokenMathCaptionStyleAndModelRoundTrip() throws {
        XCTAssertEqual(RichTextEditorViews.MediaKind(rawValue: "video"), .video)
        for (kind, bleeds, controls) in [
            (RichTextEditorViews.MediaKind.image, true, MediaControlsKind.singleImage),
            (.video, true, .singleVideo),
            (.file, false, nil),
            (.audio, false, nil),
            (.map, false, nil),
        ] as [(RichTextEditorViews.MediaKind, Bool, MediaControlsKind?)] {
            let v = modelCanvas([.media(MediaBlock(id: BlockID("m"), kind: kind, mediaID: "x"))], width: 300)
            v.mediaControlsProvider = hostedControls { _ in TestHostView() }
            layout(v)
            XCTAssertEqual(v.mediaArea(BlockID("m")).width > v.boxes[0].frame.width, bleeds)
            XCTAssertEqual(v.mediaControlsViews["m"]?.context.kind, controls)
        }

        let image = MediaBlock(id: BlockID("img"), kind: .image, mediaID: "x", displayWidth: 60, caption: [TextRun(text: "Cap")])
        let captioned = modelCanvas([.core(para("p", "ab")), .media(image)], width: 300)
        let caption = try XCTUnwrap(region(captioned, .caption(image.id)))
        XCTAssertTrue((caption.length, captioned.boxes[1].size, caption.globalStart) == (3, 8, 7))
        let capAttrs = caption.layout.attributedString.attributes(at: 0, effectiveRange: nil)
        XCTAssertEqual(shownParagraph(capAttrs[.paragraphStyle], AttributedStringMapper().styleSheet.paragraphStyle(for: .caption, attributes: ParagraphAttributes(alignment: .left)))?.alignment, .left)
        XCTAssertEqual(LoomFont.attribute(capAttrs[.font])?.pointSize ?? 0, 12, accuracy: 0.5)
        XCTAssertEqual(PlatformColor.attribute(capAttrs[.foregroundColor]), EditorAppearance.default.secondaryForeground)

        let id = BlockID("m")
        let empty = modelCanvas([.media(MediaBlock(id: id, kind: .file, mediaID: "x"))], width: 300)
        XCTAssertEqual(empty.boxes[0].size, 5)
        XCTAssertEqual(empty.mediaArea(id).height, 60, accuracy: 0.5)
        XCTAssertGreaterThan(empty.boxes[0].frame.height - (8 * 2 + empty.mediaArea(id).height + 4), 12)

        var sized = MediaBlock(id: id, kind: .map, mediaID: "x"); sized.height = 120
        XCTAssertEqual(modelCanvas([.media(sized)], width: 300).mediaArea(id).height, 120, accuracy: 0.5)

        let v = modelCanvas([.core(para("a", "Above")), .media(image), .core(para("b", "Below"))], width: 300)
        let img = try XCTUnwrap(media(v).first)
        XCTAssertEqual(img.displayWidth ?? 0, 60, accuracy: 0.5)
        XCTAssertEqual(v.currentBlocks().count, 2)
        XCTAssertEqual(v.currentModelBlocks().count, 3)

        let doc = Document(blocks: [
            para("a", "Above"),
            .media(MediaBlock(id: BlockID("img"), mediaID: "x", naturalSize: Size2D(width: 100, height: 60), caption: [TextRun(text: "Cap")])),
            para("b", "Below"),
        ])
        let tree = DocumentTree.build(from: doc)
        XCTAssertEqual(v.documentSize, DocumentTree.documentSize(doc))
        XCTAssertEqual(region(v, .caption(img.id))?.globalStart, PositionResolver.globalPosition(of: .caption(BlockID("img")), offset: 0, in: tree))

        let snap = v.currentModelBlocks()
        v.setModelBlocks([.core(para("z", "x"))], width: 300); XCTAssertEqual(v.boxes.count, 1)
        v.setModelBlocks(snap, width: 300); XCTAssertEqual(v.boxes.count, 3); XCTAssertEqual(media(v), [image])
    }

    func test_insertCaptionTypingPlaceholderClickToggleBackspaceAndUndo() throws {
        let (v, _) = seeded()
        v.setCaret(global: v.lastRenderableGlobal())
        v.insertMediaBlock(kind: .file, mediaID: "m1")
        XCTAssertEqual(media(v).count, 1)
        let file = try XCTUnwrap(media(v).first), caption = try XCTUnwrap(region(v, .caption(file.id)))
        XCTAssertEqual(v.head, caption.globalStart)
        XCTAssertTrue(v.placeholderDraws().contains { $0.text == "Add caption…" })
        v.commitText("hi")
        XCTAssertFalse(v.placeholderDraws().contains { $0.text == "Add caption…" })
        XCTAssertEqual(region(v, .caption(file.id))?.length, 2)
        let m = try XCTUnwrap(media(v).first)
        XCTAssertEqual(m.caption.map(\.text).joined(), "hi")

        v.setCaret(global: caption.globalStart); v.setSelectionHead(global: caption.globalStart + 2)
        XCTAssertTrue(v.boxes.filter { v.root.media[$0.id] != nil && (v.selFrom..<v.selTo).contains($0.start) }.isEmpty)

        v.selectMediaBlock(id: file.id)
        XCTAssertEqual(v.selectedMediaID, file.id)
        v.selectMediaBlock(id: file.id)
        XCTAssertNil(v.selectedMediaID)
        v.selectMediaBlock(id: file.id)
        v.performDeleteBackward()
        XCTAssertTrue(media(v).isEmpty)
        XCTAssertTrue(v.performCommand("undo:"))
        XCTAssertEqual(media(v).first?.mediaID, "m1")

        let (v2, _) = seeded()
        v2.setCaret(global: v2.lastRenderableGlobal())
        v2.insertMediaBlock(kind: .file, mediaID: "m2")
        v2.performDeleteBackward()
        XCTAssertTrue(media(v2).isEmpty)
        XCTAssertTrue(v2.performCommand("undo:"))
        XCTAssertEqual(media(v2).first?.mediaID, "m2")
        v2.setCaret(global: v2.boxes.first { $0.id == media(v2)[0].id }!.start)
        v2.performDeleteBackward()
        XCTAssertTrue(media(v2).isEmpty)
    }

    func test_shiftEnterInMediaCaption_exitsIntoNewParagraph() {
        let (v, win) = seeded()
        v.setCaret(global: v.lastRenderableGlobal())
        v.insertMediaBlock(kind: .file, mediaID: "m1")
        let mediaIdx = v.boxes.firstIndex { v.root.media[$0.id] != nil }!
        pressReturn(v, shift: true, in: win)
        XCTAssertEqual(v.allLeafRegions().last?.ref, .paragraph(v.boxes[mediaIdx + 1].id))
        XCTAssertEqual(v.head, v.boxes[mediaIdx + 1].start)
    }

    func test_selectionGeometryCaretHitTestOverlaysAndHostViewSync() throws {
        let v = modelCanvas([
            .core(para("a", "Above")),
            .media(MediaBlock(id: BlockID("img"), kind: .image, mediaID: "x", caption: [TextRun(text: "Caption")])),
            .core(para("b", "Below")),
        ], width: 300)
        let img = try XCTUnwrap(media(v).first), area = v.mediaArea(img.id), caption = try XCTUnwrap(region(v, .caption(img.id)))
        let rects = v.selectionRects(globalFrom: v.boxes[0].start + 2, globalTo: v.boxes[2].start + 2)
        for box in v.boxes { XCTAssertTrue(rects.contains { box.frame.intersects($0) }) }
        XCTAssertGreaterThan(v.caretRect(forGlobal: caption.globalStart).minY, area.minY)
        let gapCaret = v.caretRect(forGlobal: v.boxes[1].start)
        XCTAssertEqual(gapCaret.minX, v.boxes[1].frame.minX, accuracy: 0.5)
        XCTAssertEqual(gapCaret.height, area.height, accuracy: 0.5)
        let hit = try XCTUnwrap(v.mediaContext(atCanvasPoint: CGPoint(x: area.midX, y: area.midY)))
        XCTAssertTrue((hit.blockID, hit.kind) == (img.id.rawValue, "image"))
        XCTAssertNil(v.mediaContext(atCanvasPoint: CGPoint(x: area.midX, y: caption.canvasOrigin.y + 1)))

        v.setCaret(global: v.boxes[0].start + 2); v.setSelectionHead(global: v.boxes[2].start + 2)
        XCTAssertEqual(v.boxes.filter { v.root.media[$0.id] != nil && (v.selFrom..<v.selTo).contains($0.start) }.map(\.id), [img.id])
        v.performDeleteBackward()
        XCTAssertTrue(media(v).isEmpty)

        let vAll = modelCanvas([
            .media(MediaBlock(id: BlockID("m"), kind: .map, mediaID: "x")),
            .core(para("a", "hello")),
            .media(MediaBlock(id: BlockID("f"), kind: .file, mediaID: "y")),
            .core(para("b", "bye")),
        ], width: 400)
        vAll.selectAllText()
        XCTAssertEqual(Set(vAll.boxes.filter { vAll.root.media[$0.id] != nil && (vAll.selFrom..<vAll.selTo).contains($0.start) }.map(\.id)), [BlockID("m"), BlockID("f")])
        vAll.performDeleteBackward()
        XCTAssertTrue(media(vAll).isEmpty)
        XCTAssertEqual(vAll.currentBlocks().count, 1)

        for start in [2, 5] {
            let vSole = modelCanvas([
                .core(para("a", "hello")),
                .media(MediaBlock(id: BlockID("m"), kind: .file, mediaID: "x", caption: [TextRun(text: "cap")])),
                .mediaGroup(MediaGroupBlock(id: BlockID("g"), kind: .slideshow, mediaIDs: ["g1", "g2"], caption: [TextRun(text: "cap")])),
            ], width: 400)
            for target in [vSole.boxes[1], vSole.boxes[2]] {
                let caption = try XCTUnwrap(region(vSole, .caption(target.id)))
                vSole.setSelection(from: target.id == vSole.boxes[1].id ? vSole.boxes[0].start + start : target.start - 1, to: caption.globalStart)
                XCTAssertNil(vSole.selectedMediaID)
                XCTAssertNotEqual(vSole.selFrom, target.start)
                vSole.setSelection(from: target.start, to: caption.globalStart)
                XCTAssertEqual(vSole.selectedMediaID, target.id)
                vSole.performDeleteBackward()
                XCTAssertNil(vSole.root.media[target.id])
                XCTAssertTrue(vSole.performCommand("undo:"))
                XCTAssertNotNil(vSole.root.media[target.id])
            }
        }

        let (host, _) = seeded()
        host.frame = NSMakeRect(0, 0, 200, 200)
        let child = TestHostView(frame: NSMakeRect(10, 10, 50, 50))
        XCTAssertTrue(host.spoilerOverlay.isFlipped)
        XCTAssertNil(host.spoilerOverlay.hitTest(NSMakePoint(20, 20)))
        let surface = host.ensureMediaSelectionSurface(); surface.addNative(child)
        XCTAssertEqual(surface.view.hitTest(NSMakePoint(20, 20)), child)
        XCTAssertNil(surface.view.hitTest(NSMakePoint(120, 120)))

        let (vh, _) = seeded()
        vh.mediaBlockViewProvider = { _, _, _, w in TestHostView(frame: NSMakeRect(0, 0, w, 80)) }
        vh.setCaret(global: vh.lastRenderableGlobal())
        vh.insertMediaBlock(kind: .file, mediaID: "m1"); vh.layoutSubtreeIfNeeded()
        XCTAssertEqual(vh.mediaBlockViews.count, 1)
        XCTAssertEqual(vh.mediaArea(try XCTUnwrap(media(vh).first).id).height, 80)
        vh.setBlocks([para("q", "bye")], width: 400); vh.layoutSubtreeIfNeeded()
        XCTAssertTrue(vh.mediaBlockViews.isEmpty && vh.mediaBlockHost.subviews.isEmpty)
    }

    func test_mediaControlsAreaFramesHeightCapsSubpixelReuseAndLifecycle() throws {
        let vc = modelCanvas([.mediaGroup(MediaGroupBlock(id: BlockID("c"), kind: .collage, mediaIDs: ["a", "b"]))])
        var builds = 0
        vc.mediaControlsProvider = hostedControls { _ in builds += 1; return TestHostView() }
        vc.layoutSubtreeIfNeeded()
        let cg = try XCTUnwrap(vc.mediaControlsViews["c"])
        XCTAssertEqual(cg.context.kind, .collage)
        XCTAssertEqual(cg.context.tileFrames.count, 2)
        XCTAssertLessThan(cg.view.frame.maxY, vc.allLeafRegions()[0].canvasOrigin.y)
        XCTAssertEqual(cg.view.frame, vc.mediaArea(BlockID("c")))
        XCTAssertEqual(builds, 1)
        vc.setMediaGroupKind(groupID: BlockID("c"), kind: .slideshow); vc.layoutSubtreeIfNeeded()
        XCTAssertEqual(builds, 2)
        let sg = try XCTUnwrap(vc.mediaControlsViews["c"])
        XCTAssertEqual(sg.context.kind, .slider)
        XCTAssertEqual(sg.context.tileFrames, [CGRect(origin: .zero, size: sg.view.frame.size)])
        XCTAssertEqual(vc.editor?.setMediaHeight(600, of: BlockID("c")), true)
        _ = vc.layoutBlocks()
        XCTAssertEqual(vc.mediaArea(BlockID("c")).height, 320, accuracy: 0.5)
        vc.removeMediaBlock(id: BlockID("c")); vc.layoutSubtreeIfNeeded()
        XCTAssertNil(vc.mediaControlsViews["c"])

        let vv = modelCanvas([.media(MediaBlock(id: BlockID("v"), kind: .video, mediaID: "asset"))], width: 320)
        let vb = try XCTUnwrap(media(vv).first)
        XCTAssertEqual(vv.mediaArea(vb.id).minX, vv.boxes[0].frame.minX - 16, accuracy: 0.5)
        XCTAssertEqual(vv.mediaArea(vb.id).width, vv.boxes[0].frame.width + 16 * 2, accuracy: 0.5)
        for (height, expected): (CGFloat, CGFloat) in [(500, 320), (120, 120)] {
            XCTAssertEqual(vv.editor?.setMediaHeight(height, of: vb.id), true)
            _ = vv.layoutBlocks()
            XCTAssertEqual(vv.mediaArea(vb.id).height, expected, accuracy: 0.5)
        }
        var heights: [CGFloat] = []
        vv.mediaControlsProvider = hostedControls { heights.append($0.areaSize.height); return TestHostView() }
        for h in [CGFloat(80.1), 80.8, 81.0] {
            _ = vv.editor?.setMediaHeight(h, of: vb.id)
            _ = vv.layoutBlocks()
            vv.syncMediaControlsViews()
            let context = try XCTUnwrap(vv.mediaControlsViews["v"]?.context)
            XCTAssertEqual(context.tileFrames, [CGRect(origin: .zero, size: context.areaSize)])
            XCTAssertEqual(vv.mediaControlsViews["v"]?.view.frame.height, h)
        }
        XCTAssertEqual(heights, [80.1, 81.0])

        let vf = modelCanvas([.media(MediaBlock(id: BlockID("f"), kind: .file, mediaID: "m"))])
        vf.mediaControlsProvider = hostedControls { _ in TestHostView() }; vf.layoutSubtreeIfNeeded()
        XCTAssertNil(vf.mediaControlsViews["f"])
    }
}
