import XCTest
final class SmokeTests:XCTestCase {
    func testCompactHeaderAndImmersiveMode(){
        executionTimeAllowance=120
        continueAfterFailure=false
        let app=XCUIApplication();app.launchArguments=["-ui-testing"];app.launch()
        XCTAssertTrue(app.staticTexts["FrenchDiag"].waitForExistence(timeout:10))
        let title=app.staticTexts["FrenchDiag"]
        XCTAssertLessThan(title.frame.minX,app.frame.minX+20)
        let tile=app.descendants(matching:.any)["parameter-0C"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout:10))
        tile.tap()
        let restore=app.buttons["restore-chrome"]
        XCTAssertTrue(restore.waitForExistence(timeout:10))
        XCTAssertTrue(restore.isHittable)
        XCTAssertFalse(app.buttons["dock-0"].exists)
        tile.tap()
        XCTAssertTrue(app.buttons["dock-0"].waitForExistence(timeout:15))
        XCTAssertTrue(app.staticTexts["FrenchDiag"].exists)
        tile.doubleTap()
        XCTAssertTrue(app.buttons["Concluir"].waitForExistence(timeout:10))
        app.buttons["Concluir"].tap()
        XCTAssertTrue(app.buttons["dock-0"].waitForExistence(timeout:10))
    }
    func testNavigationAndScreenshots(){
        let app=XCUIApplication();app.launchArguments=["-ui-testing"];app.launch()
        for i in 0..<5 {
            let button=app.buttons["dock-\(i)"];XCTAssertTrue(button.waitForExistence(timeout:10));button.tap()
            let attachment=XCTAttachment(screenshot:app.screenshot());attachment.name=["Painel","Cluster","Diagnóstico","Oficina","Registros"][i];attachment.lifetime = .keepAlways;add(attachment)
        }
        let settings=app.buttons["Configurações"];XCTAssertTrue(settings.waitForExistence(timeout:5));settings.tap();XCTAssertTrue(app.navigationBars["Configurações"].waitForExistence(timeout:5))
    }
}
