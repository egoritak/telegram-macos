import XCTest
@testable import RichTextEditorViews
import RichTextEditorCore

@available(macOS 12, *)
final class CanvasImageEditTests: AppKitTestCase {
    private func docWithImage() -> DocumentCanvasSession {
        let v = canvas(["Above", "Below"], height: 400)
        caret(v, v.boxes[0].start + 5)
        v.insertMediaBlock(kind: .image, mediaID: "k")
        return v
    }

    func test_verticalNavigationAroundImage() {
        let vNav = docWithImage()
        caret(vNav, vNav.allLeafRegions()[1].globalStart); XCTAssertTrue(vNav.performCommand("moveUp:"))
        XCTAssertEqual(vNav.head, vNav.boxes[0].start + vNav.allLeafRegions()[0].length)
        caret(vNav, vNav.boxes[0].start); XCTAssertTrue(vNav.performCommand("moveDown:"))
        XCTAssertEqual(vNav.head, vNav.allLeafRegions()[1].globalStart)

        let vLead = canvas(["Below"], height: 400)
        caret(vLead, vLead.boxes[0].start); vLead.insertMediaBlock(kind: .image, mediaID: "k")
        XCTAssertTrue(vLead.performCommand("moveUp:"))
        XCTAssertEqual(vLead.currentParagraphs().first?.style, .body)
        XCTAssertEqual(vLead.currentParagraphs().first?.text.utf16.count, 0)
        XCTAssertEqual(vLead.head, vLead.boxes[0].start)
    }
}
