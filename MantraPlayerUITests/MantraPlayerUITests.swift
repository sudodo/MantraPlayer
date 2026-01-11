import XCTest

final class MantraPlayerUITests: XCTestCase {
    func testLaunch() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.waitForExistence(timeout: 2))
    }
}
