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
        // A ficha tem o botão Salvar (a lista não tem); não depende do nome do filamento, que outros testes mudam.
        XCTAssertTrue(app.buttons["Salvar"].waitForExistence(timeout: 5),
                      "tocar no filamento não abriu a ficha\n\(app.debugDescription)")
    }

    func testFilamentEditNeedsExplicitSave() {
        let app = launch(tab: 4)
        app.staticTexts["Filamentos"].firstMatch.tap()
        app.buttons["Novo filamento"].tap()
        app.cells.firstMatch.tap()
        let save = app.buttons["Salvar"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), "a ficha do filamento não tem botão Salvar")
        XCTAssertFalse(save.isEnabled, "Salvar deveria estar desabilitado sem alterações")
        let brand = app.textFields.firstMatch  // primeiro campo da ficha: Marca
        XCTAssertTrue(brand.waitForExistence(timeout: 5))
        brand.tap()
        brand.typeText("MarcaTeste")
        app.staticTexts["Identificação"].firstMatch.tap()  // toque fora fecha o teclado
        XCTAssertTrue(save.isEnabled, "Salvar deveria habilitar depois de editar")
        save.tap()
        XCTAssertFalse(save.isEnabled, "Salvar deveria desabilitar depois de salvar")
        app.navigationBars.buttons.firstMatch.tap()  // volta para a lista
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'MarcaTeste'")).firstMatch
            .waitForExistence(timeout: 5), "a lista não mostra o filamento salvo")
    }

    func testChoosingFromLibraryOpensThePhotoPicker() {
        let app = launch(tab: 1)
        let slot = app.buttons["Foto da peça"]
        XCTAssertTrue(slot.waitForExistence(timeout: 5), "quadro da foto não apareceu")
        slot.tap()
        let choose = app.buttons["Escolher da biblioteca"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5), "menu da foto não mostrou 'Escolher da biblioteca'")
        choose.tap()
        // O seletor de fotos do sistema roda fora do app: aparece como uma folha com Cancelar/Cancel e "Fotos"/"Photos".
        let cancel = app.buttons.matching(NSPredicate(format: "label IN {'Cancelar','Cancel'}")).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 8),
                      "o seletor de fotos não abriu\n\(app.debugDescription)")
    }

    func testChoosingTheLogoOpensThePhotoPicker() {
        let app = launch(tab: 4)
        app.staticTexts["Personalizar orçamento"].firstMatch.tap()
        let choose = app.buttons["Escolher logo…"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5), "botão 'Escolher logo…' não apareceu")
        choose.tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN {'Cancelar','Cancel'}")).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 8), "o seletor de fotos do logo não abriu\n\(app.debugDescription)")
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
