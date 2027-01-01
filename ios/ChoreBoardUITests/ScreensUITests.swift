import XCTest

/// 用示範資料把每個畫面走一遍，並留下截圖
final class ScreensUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ arguments: String...) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest"] + arguments
        app.launch()
    }

    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.8)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func text(_ part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }
    private func see(_ part: String, _ line: UInt = #line) { XCTAssertTrue(text(part).waitForExistence(timeout: 8), "看不到「\(part)」", line: line) }
    private func tap(_ button: String, _ line: UInt = #line) {
        let b = app.buttons[button].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "沒有「\(button)」按鈕", line: line)
        for _ in 0..<5 where !b.isHittable { app.swipeUp() }
        b.tap()
    }
    private func row(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch }
    private func type(_ value: String, into field: String) {
        let f = app.textFields[field]
        XCTAssertTrue(f.waitForExistence(timeout: 8))
        f.tap(); f.typeText(value)
    }

    func testNewFamilyFromScratch() {
        launch()
        see("試用模式"); shot("01-歡迎")
        type("Chen", into: "家庭名稱，例如：陳家"); tap("建立家庭看板")
        see("先把自己加進來"); tap("新增我自己")
        type("Mom", into: "例如：媽媽"); shot("02-新增我自己"); tap("儲存")
        see("還沒有家事"); shot("03-還沒有家事")
        tap("挑選常見家事")
        app.switches.firstMatch.switches.firstMatch.tap(); shot("04-常見家事"); tap("加入")
        see("今天還剩 1 件"); tap("我來做"); see("由你來做"); tap("完成"); see("今天的家事都做完了"); shot("05-都做完了")
        app.tabBars.buttons["設定"].tap(); see("家庭代碼")
        tap("離開這個看板"); tap("離開"); see("建立新家庭")
    }

    func testToday() {
        launch("-demo")
        see("還沒人做"); shot("10-今天")
        row("做完").tap(); app.swipeUp(); shot("11-今天下半"); app.swipeDown()
        row("吸地拖地").tap(); see("今天誰做"); shot("12-其他動作")
        tap("延到明天"); see("「吸地拖地」延到明天")
        tap("提前做之後的家事"); see("原定"); shot("13-提前做"); tap("關閉")
        row("洗碗").tap(); see("今天誰做"); tap("爸爸"); shot("14-指派"); tap("確定"); see("指派好了")
        app.buttons["加入家事"].tap(); tap("新增家事"); see("家事名稱"); tap("取消")
    }

    func testDarkModeAndLargeText() {
        launch("-demo", "-dark")
        see("還沒人做"); shot("50-深色今天")
        app.tabBars.buttons["紀錄"].tap(); shot("51-深色紀錄")
        launch("-demo", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        see("還沒人做"); shot("52-大字今天")
        app.tabBars.buttons["紀錄"].tap(); shot("53-大字紀錄")
    }

    func testWidgetViews() {
        launch("-group", "-widgets")
        see("今天還剩 4 件"); shot("70-widget")
        app.buttons["完成：洗衣服"].firstMatch.tap(); see("今天還剩 3 件")
        app.buttons["我來做：洗碗"].firstMatch.tap()
        XCTAssertTrue(app.buttons["完成：洗碗"].firstMatch.waitForExistence(timeout: 8)); shot("71-widget 按過之後")
        launch("-group", "-widgets", "-dark"); see("今天還剩 4 件"); shot("72-widget 深色")
    }

    /// 真的把 widget 加到主畫面，確認擴充功能能載入、讀得到資料、按鈕有作用
    func testWidgetOnHomeScreen() {
        launch("-group"); see("今天還剩 4 件")
        XCUIDevice.shared.press(.home)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65)).press(forDuration: 2)
        func tapHome(_ label: String, _ line: UInt = #line) {
            let b = home.buttons[label].firstMatch
            guard b.waitForExistence(timeout: 10) else { shot("79-主畫面卡住"); return XCTFail("主畫面沒有「\(label)」", line: line) }
            b.tap()
        }
        tapHome("Edit"); tapHome("Add Widget")
        let search = home.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10)); search.tap(); search.typeText("歐拉")
        shot("73-搜尋 widget")
        let found = home.cells.matching(NSPredicate(format: "label CONTAINS %@", "歐拉做家事")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 10)); found.tap()
        Thread.sleep(forTimeInterval: 2); shot("74-挑選 widget")
        home.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Add Widget")).firstMatch.tap()
        Thread.sleep(forTimeInterval: 2); XCUIDevice.shared.press(.home)
        let done = home.buttons["完成：洗衣服"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 20)); shot("75-主畫面上的 widget")
        done.tap()
        XCTAssertTrue(home.staticTexts["今天還剩 3 件"].waitForExistence(timeout: 20)); shot("76-主畫面按完成之後")
        // app 也要看到
        app.activate(); see("今天還剩 3 件")
    }

    func testCropper() {
        launch("-crop")
        see("調整大頭貼")
        app.sliders.firstMatch.adjust(toNormalizedSliderPosition: 0.4); shot("60-裁切放大")
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        middle.press(forDuration: 0.1, thenDragTo: middle.withOffset(CGVector(dx: 120, dy: 0))); shot("61-裁切往右拖")
    }

    func testCalendar() {
        launch("-demo")
        app.tabBars.buttons["日曆"].tap(); see("圓點是"); shot("20-日曆")
        app.buttons["上個月"].firstMatch.exists ? app.buttons["上個月"].firstMatch.tap() : app.swipeRight()
        shot("21-上個月")
    }

    func testRecords() {
        launch("-demo")
        app.tabBars.buttons["紀錄"].tap(); see("家事競賽"); shot("30-紀錄")
        app.swipeUp(); shot("31-成績"); app.swipeUp(); shot("32-每項家事")
        for _ in 0..<4 where !(text("清冷氣濾網").exists && text("清冷氣濾網").isHittable) { app.swipeUp() }
        text("倒垃圾").exists ? text("倒垃圾").tap() : text("清冷氣濾網").tap()
        see("這週次數"); shot("33-單一家事"); app.swipeUp(); shot("34-單一家事清單")
    }

    func testSettings() {
        launch("-demo")
        app.tabBars.buttons["設定"].tap(); see("家庭代碼"); shot("40-設定")
        text("家事設定").tap(); see("固定由"); shot("41-家事設定")
        // 清單只會建立看得到的列，要先捲到那裡
        for _ in 0..<4 where !(text("清冷氣濾網").exists && text("清冷氣濾網").isHittable) { app.swipeUp() }
        text("清冷氣濾網").tap(); see("下一次是哪個月"); shot("42-編輯家事"); tap("取消")
        app.swipeDown(); app.swipeDown(); tap("新增家事"); app.segmentedControls.buttons["每週"].tap(); shot("43-每週"); tap("取消")
        app.navigationBars.buttons.firstMatch.tap()
        text("爸爸").tap(); see("上傳大頭貼"); shot("44-編輯家人")
    }
}
