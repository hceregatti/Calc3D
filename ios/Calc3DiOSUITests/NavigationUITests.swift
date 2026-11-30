import XCTest

/// Toques de verdade na interface (simulador): garante que tocar numa linha abre o detalhe.
final class NavigationUITests: XCTestCase {
    private func launch(tab: Int) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-calc3d.initialTab", "\(tab)"]
        app.launch()
        return app
    }

    func testTappingAFilamentOpensItsDetail() {
        let app = launch(tab: 4)
        app.staticTexts["Filamentos"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Filamentos"].waitForExistence(timeout: 5), "tela Filamentos não abriu")
        app.buttons["Novo filamento"].tap()
        let row = app.cells.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "filamento criado não apareceu na lista")
        row.tap()
        XCTAssertTrue(app.navigationBars["PLA"].waitForExistence(timeout: 5),
                      "tocar no filamento não abriu a ficha\n\(app.debugDescription)")
    }

    func testTappingASavedPartOpensItsDetail() {
        let app = launch(tab: 1)
        // Salva uma peça pela tela Calcular (barra de preço + confirmação).
        let save = app.buttons["Salvar"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), "botão Salvar não apareceu")
        save.tap()
        let confirm = app.alerts.buttons["Salvar"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "confirmação de salvar não apareceu")
        confirm.tap()
        app.tabBars.buttons["Peças"].tap()
        let row = app.cells.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "peça salva não apareceu na lista")
        row.tap()
        XCTAssertTrue(app.navigationBars["Peça"].waitForExistence(timeout: 5),
                      "tocar na peça não abriu o detalhe\n\(app.debugDescription)")
    }
}
