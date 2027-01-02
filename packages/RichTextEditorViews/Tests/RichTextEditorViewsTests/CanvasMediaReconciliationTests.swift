import Foundation
import LoomNavigation
import XCTest
@testable import RichTextEditorViews
import PlatformServices
import RichTextEditorCore

@available(macOS 12, *)
final class CanvasMediaReconciliationTests: AppKitTestCase {
    private final class Preview: TestHostView {
        var mediaIDs: [String] = []
        var spoilers: [Bool] = []
        var kind: String?
    }

    private func canvas(_ blocks: [CanvasModelBlock]) -> DocumentCanvasSession {
        let canvas = DocumentCanvasSession()
        canvas.mediaBlockViewProvider = { kind, id, spoiler, width in
            let view = Preview(frame: CGRect(x: 0, y: 0, width: width, height: 100))
            view.mediaIDs = [id]
            view.spoilers = [spoiler]
            view.kind = kind
            return view
        }
        canvas.mediaGroupMosaic = { ids, width in
            ids.indices.map { CGRect(x: 0, y: CGFloat($0) * 60, width: width, height: 60) }
        }
        canvas.mediaGroupTileProvider = { id, spoiler, size in
            let view = Preview(frame: CGRect(origin: .zero, size: size))
            view.mediaIDs = [id]
            view.spoilers = [spoiler]
            return view
        }
        canvas.mediaGroupSliderUpdateProvider = { ids, _, width, _ in
            let view = Preview(frame: CGRect(x: 0, y: 0, width: width, height: 150))
            view.mediaIDs = ids
            return view
        }
        canvas.frame = CGRect(x: 0, y: 0, width: 400, height: 700)
        canvas.setModelBlocks(blocks, width: 400)
        layout(canvas)
        return canvas
    }

    private func laidOutPreview(_ key: String, in canvas: DocumentCanvasSession) -> Preview? {
        layout(canvas)
        return (canvas.mediaBlockViews[key] ?? canvas.mediaGroupTileViews[key])?.view as? Preview
    }

    private func single(_ id: String = "a", kind: RichTextEditorViews.MediaKind = .image, spoiler: Bool = false) -> CanvasModelBlock {
        .media(MediaBlock(id: BlockID("single"), kind: kind, mediaID: id, spoiler: spoiler))
    }

    private func group(_ kind: MediaGroupKind, ids: [String] = ["a", "b"], spoilers: [Bool] = []) -> CanvasModelBlock {
        .mediaGroup(MediaGroupBlock(id: BlockID("group"), kind: kind, mediaIDs: ids, spoilers: spoilers))
    }

    func test_singleReplacementUndoRedoReconcilesPreviewAndOverlay() throws {
        let canvas = canvas([single()])
        var removed: [TestHostView] = []
        canvas.mediaBlockViewWillRemove = { removed.append($0.appKitView!) }
        let original = try XCTUnwrap(canvas.mediaBlockViews["single"])
        canvas.replaceMedia(blockID: "single", newMediaID: "b")
        XCTAssertEqual(laidOutPreview("single", in: canvas)?.mediaIDs, ["b"])
        XCTAssertNil(original.view.appKitView?.superview)
        XCTAssertEqual(canvas.mediaSelectionSurface?.selectionFrame("single:single"), canvas.mediaBlockViews["single"]?.view.frame)
        XCTAssertTrue(canvas.performCommand("undo:"))
        XCTAssertEqual(laidOutPreview("single", in: canvas)?.mediaIDs, ["a"])
        XCTAssertTrue(canvas.performCommand("redo:"))
        XCTAssertEqual(laidOutPreview("single", in: canvas)?.mediaIDs, ["b"])
        XCTAssertEqual(removed.count, 3)
        XCTAssertEqual(Set(removed.map(ObjectIdentifier.init)).count, 3)
        layout(canvas)
        XCTAssertEqual(removed.count, 3)
    }

    func test_singleSpoilerUndoRedoReconcilesPreview() {
        let canvas = canvas([single()])
        canvas.setMediaSpoiler(blockID: BlockID("single"), tileIndex: nil, spoiler: true)
        assertUndo(in: canvas, laidOutPreview("single", in: canvas)?.spoilers, from: [false], to: [true])
    }

    func test_singleSameIdentityDifferentKindRebuildsPreview() {
        let canvas = canvas([single(kind: .image)])
        canvas.setModelBlocks([single(kind: .video)], width: 400)
        XCTAssertEqual(laidOutPreview("single", in: canvas)?.kind, "video")
    }

    func test_convertSpoileredSingleToGroupCarriesItsMediaAndUndoes() throws {
        let canvas = canvas([.media(MediaBlock(id: BlockID("single"), kind: .image, mediaID: "a",
                                               caption: [TextRun(text: "Cap")], spoiler: true))])
        canvas.convertMediaToGroup(blockID: BlockID("single"), addingMediaIDs: ["b"])
        guard case .mediaGroup(let group) = try XCTUnwrap(canvas.currentModelBlocks().first) else { return XCTFail() }
        XCTAssertEqual(group.mediaIDs, ["a", "b"])
        XCTAssertEqual(group.spoilers.first, true)
        XCTAssertEqual(region(canvas, .caption(group.id))?.layout.attributedString.string, "Cap")
        XCTAssertTrue(canvas.performCommand("undo:"))
        guard case .media(let restored) = try XCTUnwrap(canvas.currentModelBlocks().first) else { return XCTFail() }
        XCTAssertEqual(restored.mediaID, "a")
        XCTAssertTrue(restored.spoiler)
        XCTAssertEqual(region(canvas, .caption(restored.id))?.layout.attributedString.string, "Cap")
    }

    func test_captionUndoAndSnapshotReuseUnchangedPreviews() throws {
        let canvas = canvas([single(), group(.collage)])
        let singleView = try XCTUnwrap(canvas.mediaBlockViews["single"])
        let tile = try XCTUnwrap(canvas.mediaGroupTileViews["group#0"])
        var removed = 0
        canvas.mediaBlockViewWillRemove = { _ in removed += 1 }
        canvas.setCaret(global: region(canvas, .caption(BlockID("single")))!.globalStart)
        canvas.commitText("caption")
        layout(canvas)
        XCTAssertTrue(canvas.performCommand("undo:"))
        layout(canvas)
        canvas.setModelBlocks(canvas.currentModelBlocks(), width: 400)
        layout(canvas)
        XCTAssertTrue(canvas.mediaBlockViews["single"] === singleView)
        XCTAssertTrue(canvas.mediaGroupTileViews["group#0"] === tile)
        XCTAssertEqual(removed, 0)
    }

    func test_singleMissingReplacementDropsStaleViewAndRetries() throws {
        let canvas = canvas([single()])
        let old = try XCTUnwrap(canvas.mediaBlockViews["single"])
        var removed = 0
        canvas.mediaBlockViewWillRemove = { _ in removed += 1 }
        let provider = canvas.mediaBlockViewProvider
        canvas.mediaBlockViewProvider = { _, _, _, _ in nil }
        canvas.setModelBlocks([single("missing")], width: 400)
        layout(canvas)
        XCTAssertNil(canvas.mediaBlockViews["single"])
        XCTAssertNil(old.view.appKitView?.superview)
        XCTAssertNil(canvas.mediaSelectionSurface?.selectionFrame("single:single"))
        XCTAssertEqual(removed, 1)
        canvas.mediaBlockViewProvider = provider
        canvas.syncMediaBlockViews()
        XCTAssertEqual((canvas.mediaBlockViews["single"]?.view as? Preview)?.mediaIDs, ["missing"])
        XCTAssertEqual(removed, 1)
    }

    func test_collageReplacementUndoRedoReusesUnaffectedTile() throws {
        let canvas = canvas([group(.collage)])
        let unchanged = try XCTUnwrap(canvas.mediaGroupTileViews["group#1"])
        var removed = 0
        canvas.mediaBlockViewWillRemove = { _ in removed += 1 }
        canvas.replaceGroupMedia(groupID: "group", index: 0, newMediaID: "c")
        assertUndo(in: canvas, laidOutPreview("group#0", in: canvas)?.mediaIDs, from: ["a"], to: ["c"])
        XCTAssertTrue(canvas.mediaGroupTileViews["group#1"] === unchanged)
        XCTAssertEqual(removed, 3)
    }

    func test_collageSpoilerUndoRedoReusesUnaffectedTile() throws {
        let canvas = canvas([group(.collage)])
        let unchanged = try XCTUnwrap(canvas.mediaGroupTileViews["group#1"])
        canvas.setMediaSpoiler(blockID: BlockID("group"), tileIndex: 0, spoiler: true)
        assertUndo(in: canvas, laidOutPreview("group#0", in: canvas)?.spoilers, from: [false], to: [true])
        XCTAssertTrue(canvas.mediaGroupTileViews["group#1"] === unchanged)
    }

    func test_collageRemovalUndoReconcilesShiftedTiles() {
        let canvas = canvas([group(.collage, ids: ["a", "b", "c"])])
        canvas.removeCollageTile(group: BlockID("group"), index: 0)
        XCTAssertEqual(laidOutPreview("group#0", in: canvas)?.mediaIDs, ["b"])
        XCTAssertEqual((canvas.mediaGroupTileViews["group#1"]?.view as? Preview)?.mediaIDs, ["c"])
        XCTAssertNil(canvas.mediaGroupTileViews["group#2"])
        XCTAssertTrue(canvas.performCommand("undo:"))
        XCTAssertEqual(laidOutPreview("group#0", in: canvas)?.mediaIDs, ["a"])
        XCTAssertEqual((canvas.mediaGroupTileViews["group#2"]?.view as? Preview)?.mediaIDs, ["c"])
    }

    func test_sliderAddReplaceRemoveUndoRedoReconcilesLegacyProvider() {
        let canvas = canvas([group(.slideshow)])
        var removed: [TestHostView] = []
        canvas.mediaBlockViewWillRemove = { removed.append($0.appKitView!) }
        canvas.addMediaToGroup(groupID: BlockID("group"), mediaIDs: ["c"])
        assertUndo(in: canvas, laidOutPreview("group#slider", in: canvas)?.mediaIDs, from: ["a", "b"], to: ["a", "b", "c"])
        canvas.replaceGroupMedia(groupID: "group", index: 1, newMediaID: "d")
        XCTAssertEqual(laidOutPreview("group#slider", in: canvas)?.mediaIDs, ["a", "d", "c"])
        XCTAssertTrue(canvas.performCommand("undo:"))
        XCTAssertEqual(laidOutPreview("group#slider", in: canvas)?.mediaIDs, ["a", "b", "c"])
        canvas.removeCollageTile(group: BlockID("group"), index: 0)
        XCTAssertEqual(laidOutPreview("group#slider", in: canvas)?.mediaIDs, ["b", "c"])
        XCTAssertEqual(removed.count, 6)
        XCTAssertTrue(removed.allSatisfy { $0.superview == nil })
    }

    func test_sliderSnapshotReorderReconcilesAndUnchangedSnapshotReuses() throws {
        let canvas = canvas([group(.slideshow)])
        let original = try XCTUnwrap(canvas.mediaGroupTileViews["group#slider"])
        canvas.setModelBlocks(canvas.currentModelBlocks(), width: 400)
        layout(canvas)
        XCTAssertTrue(canvas.mediaGroupTileViews["group#slider"] === original)
        canvas.setModelBlocks([group(.slideshow, ids: ["b", "a"])], width: 400)
        XCTAssertEqual(laidOutPreview("group#slider", in: canvas)?.mediaIDs, ["b", "a"])
    }

    func test_sliderUnavailableReplacementDropsStaleViewAndRetries() throws {
        let canvas = canvas([group(.slideshow)])
        let original = try XCTUnwrap(canvas.mediaGroupTileViews["group#slider"])
        let provider = canvas.mediaGroupSliderUpdateProvider
        var removed = 0
        canvas.mediaBlockViewWillRemove = { _ in removed += 1 }
        canvas.mediaGroupSliderUpdateProvider = nil
        canvas.addMediaToGroup(groupID: BlockID("group"), mediaIDs: ["c"])
        layout(canvas)
        XCTAssertNil(canvas.mediaGroupTileViews["group#slider"])
        XCTAssertNil(original.view.appKitView?.superview)
        XCTAssertEqual(removed, 1)
        canvas.mediaGroupSliderUpdateProvider = provider
        canvas.syncMediaGroupViews()
        XCTAssertEqual((canvas.mediaGroupTileViews["group#slider"]?.view as? Preview)?.mediaIDs, ["a", "b", "c"])
        XCTAssertEqual(removed, 1)
    }

    func test_groupKindAndDeletionTearDownHostedPreviewsOnce() {
        let canvas = canvas([group(.slideshow)])
        var removed: [TestHostView] = []
        canvas.mediaBlockViewWillRemove = { removed.append($0.appKitView!) }
        canvas.setMediaGroupKind(groupID: BlockID("group"), kind: .collage)
        layout(canvas)
        XCTAssertNil(canvas.mediaGroupTileViews["group#slider"])
        XCTAssertEqual(removed.count, 1)
        canvas.setMediaGroupKind(groupID: BlockID("group"), kind: .slideshow)
        layout(canvas)
        XCTAssertEqual(removed.count, 3)
        XCTAssertNil(canvas.mediaSelectionSurface?.selectionFrame("collage:group#0"))
        XCTAssertNil(canvas.mediaSelectionSurface?.selectionFrame("collage:group#1"))
        canvas.removeMediaBlock(id: BlockID("group"))
        layout(canvas)
        XCTAssertEqual(removed.count, 4)
        XCTAssertTrue(canvas.mediaGroupTileViews.isEmpty)
        XCTAssertEqual(Set(removed.map(ObjectIdentifier.init)).count, 4)
    }

    func test_canvasDeinitTearsDownSingleCollageAndSlider() {
        for kind in [MediaGroupKind.collage, .slideshow] {
            var removed = 0
            weak var released: DocumentCanvasSession?
            autoreleasepool {
                let canvas = canvas([single(), group(kind)])
                released = canvas
                canvas.mediaBlockViewWillRemove = { _ in removed += 1 }
            }
            XCTAssertNil(released)
            XCTAssertEqual(removed, kind == .collage ? 3 : 2)
        }
    }
}
