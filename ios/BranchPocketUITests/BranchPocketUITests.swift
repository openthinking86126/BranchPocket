import XCTest

/// Walks every screen against the Mac service already configured on the device and attaches a
/// screenshot of each. Browsing is read-only; `testCustomGroup` creates a temporary group and
/// deletes it again.
final class BranchPocketUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func testDemoScreens() {
        app.launchArguments = ["--design-fixture"]
        app.launch()
        let row = app.buttons.matching(identifier: "repository-row")
            .matching(NSPredicate(format: "label CONTAINS %@", "PaperGarden")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        snap("demo-home")
        row.tap()
        let file = app.buttons["file-row"].firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 8))
        snap("demo-repository")
        file.tap()
        XCTAssertTrue(app.navigationBars["LoginView.swift"].waitForExistence(timeout: 8))
        snap("demo-diff")
    }

    func testProgressiveRepositoryLoading() {
        app.launchArguments = ["--repository-loading-fixture"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Demo Mac"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["全部仓库"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["3"].exists)
        snap("扫描优化-概览先显示")
        let archive = app.buttons["smart-长期未动"]
        XCTAssertTrue(archive.waitForExistence(timeout: 8))
        archive.tap()
        XCTAssertTrue(app.navigationBars["长期未动"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["archive-repo"].waitForExistence(timeout: 3))
        snap("扫描优化-低频仓库按需加载")
        let old = app.images["stale-summary"]
        XCTAssertTrue(old.exists)
        let cleared = NSPredicate(format: "exists == false")
        expectation(for: cleared, evaluatedWith: old)
        waitForExpectations(timeout: 20)
        XCTAssertTrue(app.staticTexts["main"].exists)
        snap("扫描优化-按需状态已更新")
    }

    /// Fresh simulator: the unpaired home leads straight to pairing; nothing is sent to a Mac.
    func testPairingScreen() {
        app.launch()
        let connect = app.buttons["连接 Mac"]
        XCTAssertTrue(connect.waitForExistence(timeout: 10))
        connect.tap()
        XCTAssertTrue(app.navigationBars["连接 Mac"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["附近的 Mac"].exists)
        XCTAssertFalse(app.buttons["下一步"].isEnabled)
        snap("配对-查找附近的 Mac")
    }

    /// Read-only visual pass over the redesigned screens with real data.
    func testDesignScreenshots() {
        app.launch()
        snap("设计-01-启动瞬间")
        waitForOverview()
        sleep(5)
        snap("设计-02-首页")
        app.swipeUp()
        snap("设计-03-首页-分组")
        app.swipeUp()
        snap("设计-04-首页-底部")
        app.swipeDown(); app.swipeDown()
        app.buttons["attention-link"].tap()
        XCTAssertTrue(app.buttons["repository-row"].firstMatch.waitForExistence(timeout: 10))
        snap("设计-05-需要处理")
        back()
        openRepository()
        snap("设计-06-详情")
    }

    func testBrowseAllScreens() {
        app.launch()
        waitForOverview()
        snap("01-分组总览")
        app.swipeUp()
        snap("02-分组总览-来源")
        app.swipeDown()

        app.buttons["group-Projects"].tap()
        XCTAssertTrue(app.buttons["repository-row"].firstMatch.waitForExistence(timeout: 5))
        snap("03-文件夹-Projects")
        back()

        app.buttons["attention-link"].tap()
        XCTAssertTrue(app.buttons["repository-row"].firstMatch.waitForExistence(timeout: 5))
        snap("03-需要处理")
        app.buttons["排序"].tap()
        snap("04-排序菜单")
        app.buttons["最近提交"].firstMatch.tap()
        app.buttons["repository-row"].firstMatch.press(forDuration: 1.2)
        snap("05-长按菜单")
        app.buttons["添加到分组…"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 5))
        snap("06-添加到分组")
        app.buttons["完成"].tap()
        back()

        openRepository()
        snap("07-详情-改动")

        let fileRow = app.buttons["file-row"].firstMatch
        if fileRow.waitForExistence(timeout: 5) {
            fileRow.tap()
            XCTAssertTrue(app.buttons["不换行"].waitForExistence(timeout: 30))
            sleep(1)
            snap("08-文件差异")
            back()
        }

        segment("提交").tap()
        snap("09-提交列表")
        let commitRow = app.buttons["commit-row"].firstMatch
        XCTAssertTrue(commitRow.waitForExistence(timeout: 10))
        commitRow.tap()
        sleep(2)
        snap("10-提交详情")
        back()

        segment("分支").tap()
        snap("11-分支")

        back()
        leaveSearch()
        app.buttons["连接设置"].tap()
        XCTAssertTrue(app.navigationBars["账号与电脑"].waitForExistence(timeout: 5))
        snap("12-连接设置")
        app.buttons["完成"].tap()
    }

    /// Creates a temporary group, adds BranchPocket to it, checks it shows up, then deletes the group.
    func testCustomGroup() {
        let name = "UITest"
        app.launch()
        waitForOverview()

        app.swipeUp()
        app.buttons["新建分组"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(name)
        app.alerts.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10))
        snap("G1-新建分组")

        search("iOS/BranchPocket")
        app.buttons["repository-row"].firstMatch.press(forDuration: 1.2)
        app.buttons["添加到分组…"].tap()
        let option = app.buttons.containing(.staticText, identifier: name).firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.tap()
        XCTAssertTrue(app.images["已添加"].waitForExistence(timeout: 10))
        snap("G2-已添加到分组")
        app.buttons["完成"].tap()
        leaveSearch()

        app.swipeUp()
        app.staticTexts[name].tap()
        XCTAssertTrue(app.buttons["repository-row"].firstMatch.waitForExistence(timeout: 5))
        snap("G3-分组内容")
        back()

        app.staticTexts[name].press(forDuration: 1.2)
        app.buttons["删除"].firstMatch.tap()
        app.buttons["删除分组"].tap()
        XCTAssertTrue(app.staticTexts[name].waitForNonExistence(timeout: 10))
        snap("G4-已删除分组")
    }

    /// Small screen + largest non-accessibility text size: where truncation and wrapping break first.
    func testLargeText() {
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        waitForOverview()
        snap("大字-01-分组总览")
        openRepository()
        snap("大字-02-详情")
    }

    // MARK: Helpers

    private func waitForOverview() {
        XCTAssertTrue(app.descendants(matching: .any)["connection-route"].waitForExistence(timeout: 90),
                      "分组总览未加载：确认手机已配置连接且 Mac 服务在运行")
    }

    private func search(_ text: String) {
        let field = app.searchFields.firstMatch
        if !field.exists { app.swipeDown() }
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
        field.typeText(text)
        XCTAssertTrue(app.buttons["repository-row"].firstMatch.waitForExistence(timeout: 5))
    }

    private func leaveSearch() {
        if app.buttons["关闭"].exists { app.buttons["关闭"].tap() }
    }

    /// Opens BranchPocket itself: it is known to exist and usually has uncommitted work.
    private func openRepository() {
        search("iOS/BranchPocket")
        app.buttons["repository-row"].firstMatch.tap()
        XCTAssertTrue(segment("提交").waitForExistence(timeout: 60))
        sleep(1)
    }

    private func back() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    private func segment(_ prefix: String) -> XCUIElement {
        app.segmentedControls.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
