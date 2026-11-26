import XCTest
final class SmokeTests:XCTestCase {
    func testNavigationAndScreenshots(){
        let app=XCUIApplication();app.launchArguments=["-ui-testing"];app.launch()
        for i in 0..<5 {
            let button=app.buttons["dock-\(i)"];XCTAssertTrue(button.waitForExistence(timeout:10));button.tap()
            let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name=["Painel","Cluster","Diagnóstico","Oficina","Registros"][i];attachment.lifetime = .keepAlways;add(attachment)
        }
        let settings=app.buttons["Configurações"];XCTAssertTrue(settings.waitForExistence(timeout:5));settings.tap();XCTAssertTrue(app.navigationBars["Configurações"].waitForExistence(timeout:5))
    }
}
