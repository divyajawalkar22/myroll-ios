import XCTest
@testable import MyRoll

/// Same cases as Android `TabSlideTest`.
final class TabSlideTests: XCTestCase {
    func testTheMiddleOfEachTabIsThatTab() {
        for tab in 0..<5 {
            XCTAssertEqual(TabSlide.position(at: CGFloat(tab) * 100 + 50, width: 500, count: 5), Double(tab), accuracy: 0.001)
        }
    }

    func testPastTheEndsStaysOnTheLastTab() {
        XCTAssertEqual(TabSlide.position(at: -80, width: 500, count: 5), 0)
        XCTAssertEqual(TabSlide.position(at: 900, width: 500, count: 5), 4)
        XCTAssertEqual(TabSlide.position(at: 30, width: 0, count: 5), 0)
    }

    func testIconsGrowOnlyNearTheFinger() {
        XCTAssertEqual(TabSlide.scale(tab: 2, finger: 2), 1.2, accuracy: 0.001)
        XCTAssertEqual(TabSlide.scale(tab: 0, finger: 2), 1)
        XCTAssertEqual(TabSlide.scale(tab: 2, finger: nil), 1)
    }
}
