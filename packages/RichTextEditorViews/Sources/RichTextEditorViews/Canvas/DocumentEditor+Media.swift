import Foundation
import RichTextEditorCore

@available(macOS 12, *)
extension DocumentEditor {
    func insertMediaBlock(kind: MediaKind, mediaID: String) {
        apply(editor?.insertMediaBlock(kind: kind, mediaID: mediaID))
    }

    var selectedMediaID: BlockID? {
        guard hasSelection, let media = boxes.first(where: { $0.start == selFrom }), case .media = media.content,
              let caption = root.regions([media]).first, selTo <= caption.globalStart else { return nil }
        return media.id
    }

    func selectMediaBlock(id: BlockID) {
        guard case .media = root.media[id], let media = boxes.first(where: { $0.id == id }),
              let caption = root.regions([media]).first else { return }
        takeFocus()
        setSelection(from: media.start, to: selectedMediaID == id ? media.start : caption.globalStart)
    }

    func mediaContext(atCanvasPoint p: CGPoint) -> EditorMediaContext? {
        for box in boxes {
            guard case .media(_, let caption, _) = box.content, p.y >= box.frame.minY, p.y < box.at(caption).y else { continue }
            switch root.media[box.id] {
            case .media(let single): return EditorMediaContext(blockID: box.id.rawValue, kind: single.kind.rawValue)
            case .mediaGroup(let group): return EditorMediaContext(blockID: box.id.rawValue, kind: group.kind.rawValue)
            default: continue
            }
        }
        return nil
    }

    func insertMediaGroup(kind: MediaGroupKind, mediaIDs: [String]) {
        apply(editor?.insertMediaGroup(kind: kind, mediaIDs: mediaIDs))
    }

    func selectCollageTile(group: BlockID, index: Int) {
        takeFocus()
        apply(editor?.selectCollageTile(group: group, index: index))
    }

    func removeCollageTile(group: BlockID, index: Int) { apply(editor?.removeCollageTile(group: group, index: index)) }
    func removeMediaBlock(id: BlockID) { apply(editor?.deleteMediaBlock(id)) }
    func addMediaToGroup(groupID: BlockID, mediaIDs: [String]) { apply(editor?.addToMediaGroup(groupID, mediaIDs: mediaIDs)) }

    public func replaceGroupMedia(groupID: String, index: Int, newMediaID: String) {
        apply(editor?.replaceMedia(BlockID(groupID), tile: index, mediaID: newMediaID))
        dropHostedMedia(groupID, tile: index, controls: true)
    }

    public func replaceMedia(blockID: String, newMediaID: String) {
        apply(editor?.replaceMedia(BlockID(blockID), tile: nil, mediaID: newMediaID))
        dropHostedMedia(blockID, tile: nil, controls: true)
    }

    func setMediaGroupKind(groupID: BlockID, kind: MediaGroupKind) { apply(editor?.setMediaGroupKind(groupID, kind)) }

    func isMediaSpoiler(blockID: BlockID, tileIndex: Int?) -> Bool {
        switch root.media[blockID] {
        case .media(let media): return media.spoiler
        case .mediaGroup(let group):
            guard let tileIndex, group.spoilers.indices.contains(tileIndex) else { return false }
            return group.spoilers[tileIndex]
        default: return false
        }
    }

    func setMediaSpoiler(blockID: BlockID, tileIndex: Int?, spoiler: Bool) {
        guard mediaID(forBlock: blockID, tileIndex: tileIndex) != nil,
              isMediaSpoiler(blockID: blockID, tileIndex: tileIndex) != spoiler,
              let reply = editor?.setMediaSpoiler(blockID, tile: tileIndex, spoiler: spoiler) else { return }
        apply(reply)
        guard !reply.changed.isEmpty else { return }
        dropHostedMedia(blockID.rawValue, tile: tileIndex, controls: false)
        syncHostedMedia()
    }

    func convertMediaToGroup(blockID: BlockID, kind: MediaGroupKind = .collage, addingMediaIDs: [String]) {
        apply(editor?.makeMediaGroup(from: blockID, kind: kind, adding: addingMediaIDs))
    }

    func mediaID(forBlock id: BlockID, tileIndex: Int?) -> String? {
        switch root.media[id] {
        case .media(let media): return media.mediaID
        case .mediaGroup(let group):
            guard let tileIndex, group.mediaIDs.indices.contains(tileIndex) else { return nil }
            return group.mediaIDs[tileIndex]
        default: return nil
        }
    }
}
