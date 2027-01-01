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
    /// 視窗後面可能有同名的列，要找點得到的那個
    private func row(_ title: String) -> XCUIElement {
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title))
        _ = all.firstMatch.waitForExistence(timeout: 8)
        return all.allElementsBoundByIndex.first(where: \.isHittable) ?? all.firstMatch
    }
    /// 滑到最底時，最後一項要完整露在底部按鈕上面
    private func checkPickBottom(_ name: String) {
        for _ in 0..<4 { app.swipeUp() }
        shot(name)
        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "我來做這", "勾選想做")).firstMatch
        XCTAssertLessThanOrEqual(row("清冷氣濾網").frame.maxY, confirm.frame.minY)
    }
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
        row("倒垃圾").coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap(); see("編輯這件家事"); shot("15-家人的家事"); tap("取消")
        row("吸地拖地").tap(); see("延到明天"); shot("12-其他動作")
        tap("延到明天"); see("「吸地拖地」延到明天")
        tap("挑幾件來做"); see("你有多少時間"); tap("15 分內"); row("洗碗").tap(); see("我來做這 1 件・約 15 分鐘"); shot("13-挑家事")
        row("換床單").tap(); see("我來做這 2 件・約 30 分鐘")
        tap("不限"); checkPickBottom("13b-挑家事滑到底"); tap("關閉")
        row("洗碗").tap(); see("今天誰做"); tap("爸爸"); shot("14-指派"); tap("確定"); see("指派好了")
    }

    func testDoAgain() {
        launch("-demo")
        see("今天還剩 4 件"); row("做完 1 件").tap()
        for _ in 0..<4 where !row("澆花").isHittable { app.swipeUp() }
        row("澆花").tap(); see("復原成還沒做"); shot("16-做完的家事")
        tap("再做一次"); see("這次誰做"); shot("17-再做一次選人"); tap("加入")
        // 出現在「輪到你」，只能完成、取消或換人
        see("今天還剩 5 件"); app.swipeDown(); see("第 2 次"); shot("18-輪到你")
        func open() { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "澆花", "第 2 次")).firstMatch.tap() }
        open(); see("取消這次，不做了"); shot("19-再做一次的視窗")
        for no in ["延到明天", "跳過這次", "編輯這件家事"] { XCTAssertFalse(app.buttons[no].exists, no) }
        tap("取消這次，不做了"); see("今天還剩 4 件")
        for _ in 0..<4 where !row("澆花").isHittable { app.swipeUp() }
        row("澆花").tap(); tap("再做一次"); tap("加入"); see("今天還剩 5 件"); app.swipeDown()
        open(); tap("完成了"); see("今天還剩 4 件")
        // 還是一列，點進去才有每一次
        XCTAssertTrue(row("做完 1 件").exists)
        for _ in 0..<4 where !row("澆花").isHittable { app.swipeUp() }
        see("2 次"); shot("16b-做了兩次")
        row("澆花").tap(); see("做了 2 次"); shot("16c-每一次")
        row("第 2 次").tap(); see("刪掉這一次"); shot("16d-第二次"); tap("刪掉這一次"); see("做了 1 次")
    }

    func testDarkModeAndLargeText() {
        launch("-demo", "-dark")
        see("還沒人做"); shot("50-深色今天")
        app.tabBars.buttons["家事"].tap(); see("廚房"); shot("54-深色家事")
        app.tabBars.buttons["紀錄"].tap(); see("完成度"); shot("51-深色紀錄")
        row("件數").tap(); app.swipeUp(); shot("51b-深色家人比較"); app.swipeDown(); row("爸爸").tap(); shot("51c-深色只看爸爸")
        app.tabBars.buttons["設定"].tap(); see("家庭代碼"); shot("59-深色設定")
        launch("-demo", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        see("還沒人做"); shot("52-大字今天")
        app.tabBars.buttons["紀錄"].tap(); shot("53-大字紀錄")
        app.swipeUp(); shot("53b-大字紀錄圖表"); app.swipeUp(); shot("55-大字家人比較")
        app.segmentedControls.buttons.element(boundBy: 2).tap(); shot("53c-大字上個月"); app.swipeUp(); app.swipeUp()
        for _ in 0..<3 where !row("爸爸").isHittable { app.swipeUp() }
        row("爸爸").tap(); see("篩選家人：爸爸"); shot("53e-大字只看爸爸")
        app.tabBars.buttons["設定"].tap(); see("家庭代碼"); shot("59b-大字設定")
        app.tabBars.buttons["家事"].tap(); see("廚房"); shot("56-大字家事")
        app.tabBars.buttons["今天"].tap(); tap("挑幾件來做"); see("你有多少時間"); shot("57-大字挑家事"); checkPickBottom("58-大字挑家事滑到底")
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

    func testChores() {
        launch("-demo")
        app.tabBars.buttons["家事"].tap(); see("廚房"); shot("20-家事依區域")
        app.segmentedControls.buttons["時間"].tap(); shot("21-家事依時間")
        app.segmentedControls.buttons["頻率"].tap(); see("每週"); shot("22-家事依頻率")
        app.segmentedControls.buttons["區域"].tap()
        app.swipeUp(); tap("一次分類好"); see("分類家事"); shot("23-分類"); tap("儲存"); see("分類好了")
        for _ in 0..<4 { app.swipeUp() }
        shot("20b-家事滑到底")
        XCTAssertLessThanOrEqual(row("洗衣服").frame.maxY, app.buttons["加入家事"].frame.minY)
        row("倒垃圾").tap(); see("多久做一次"); shot("24-單一家事"); XCTAssertFalse(app.buttons["加入家事"].isHittable)
        app.swipeUp(); shot("25-單一家事清單"); app.swipeDown()
        tap("編輯這件家事"); see("大概多久"); shot("26-編輯家事"); app.segmentedControls.buttons["每週"].tap(); shot("27-每週"); tap("取消")
        // 分頁本身沒有導覽列，從左邊滑也要能返回
        see("多久做一次")
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
        edge.press(forDuration: 0.1, thenDragTo: edge.withOffset(CGVector(dx: 320, dy: 0)))
        XCTAssertTrue(app.segmentedControls.buttons["區域"].waitForExistence(timeout: 8)); shot("28-左滑返回")
        app.buttons["加入家事"].tap(); tap("新增家事"); see("家事名稱"); tap("取消")
        // 改了區域和時間，清單要跟著換
        row("清冷氣濾網").tap(); tap("編輯這件家事"); tap("院子"); tap("30 分"); tap("儲存"); see("已儲存「清冷氣濾網」")
        app.navigationBars.buttons.firstMatch.tap()
        let edited = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "清冷氣濾網", "30 分")).firstMatch
        for _ in 0..<4 where !edited.exists { app.swipeUp() }
        XCTAssertTrue(edited.exists)
        app.segmentedControls.buttons["區域"].tap(); see("院子"); shot("29-改完區域")
    }

    func testInterval() {
        launch("-demo")
        app.tabBars.buttons["家事"].tap(); app.buttons["加入家事"].tap(); tap("新增家事")
        type("Plants\n", into: "例如：洗碗") // 換行收起鍵盤，不然會蓋住下面的選項
        for _ in 0..<4 where !app.segmentedControls.buttons["每幾天"].isHittable { app.swipeUp() }
        app.segmentedControls.buttons["每幾天"].tap(); see("隔 3 天再做"); shot("80-每幾天")
        let days = app.textFields["天數"]
        days.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        days.typeText(XCUIKeyboardKey.delete.rawValue)
        see("請輸入 1 到 365 天"); XCTAssertFalse(app.buttons["儲存"].isEnabled)
        days.typeText("10"); see("隔 10 天再做"); shot("81-輸入天數")
        app.toolbars.buttons["完成"].tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5)); tap("儲存"); see("已儲存「Plants」")
        app.tabBars.buttons["今天"].tap(); see("今天還剩 5 件")
        for _ in 0..<4 where !row("Plants").isHittable { app.swipeUp() }
        row("Plants").tap(); see("每 10 天"); shot("82-點開"); tap("完成了"); see("「Plants」完成了，下次"); shot("83-做完")
        app.tabBars.buttons["家事"].tap()
        for _ in 0..<5 where !row("Plants").isHittable { app.swipeUp() }
        see("每 10 天・下次"); shot("84-家事列")
        row("Plants").tap(); tap("編輯這件家事")
        for _ in 0..<4 where !app.segmentedControls.buttons["每幾天"].isHittable { app.swipeUp() }
        see("上次是"); XCTAssertFalse(text("第一次").exists); shot("85-做過之後編輯")
    }

    /// 每幾天和只有一次的家事，填了時間就在那個時間底下，沒填就在「還沒分類」
    func testTimeGroupHasEveryKind() {
        launch("-demo")
        app.tabBars.buttons["家事"].tap()
        for (name, rule, time) in [("Gap30", "每幾天", "30 分"), ("Once30", "只有一次", "30 分"), ("GapNone", "每幾天", nil), ("OnceNone", "只有一次", nil)] {
            app.buttons["加入家事"].tap(); tap("新增家事"); type(name + "\n", into: "例如：洗碗")
            if let time { tap(time) }
            for _ in 0..<4 where !app.segmentedControls.buttons[rule].isHittable { app.swipeUp() }
            app.segmentedControls.buttons[rule].tap(); tap("儲存"); see("已儲存「\(name)」")
        }
        app.segmentedControls.buttons["時間"].tap(); see("Gap30"); shot("86-依時間")
        for name in ["Gap30", "Once30", "GapNone", "OnceNone"] {
            for _ in 0..<4 where !row(name).exists { app.swipeUp() }
            XCTAssertTrue(row(name).exists, name)
        }
        shot("87-依時間下半")
    }

    func testFinishedOnceStays() {
        launch("-demo")
        app.tabBars.buttons["家事"].tap(); app.buttons["加入家事"].tap(); tap("新增家事")
        type("Shelf\n", into: "例如：洗碗")
        for _ in 0..<4 where !app.segmentedControls.buttons["只有一次"].isHittable { app.swipeUp() }
        app.segmentedControls.buttons["只有一次"].tap(); tap("儲存"); see("已儲存「Shelf」")
        app.tabBars.buttons["今天"].tap()
        for _ in 0..<4 where !row("Shelf").isHittable { app.swipeUp() }
        row("Shelf").tap(); tap("完成了"); see("「Shelf」完成了")
        app.tabBars.buttons["家事"].tap(); app.segmentedControls.buttons["頻率"].tap(); see("每天")
        for _ in 0..<4 where !app.buttons["再做一次：Shelf"].isHittable { app.swipeUp() }
        shot("88-做完的單次"); tap("再做一次：Shelf"); see("這次誰做"); tap("加入"); see("「Shelf」再做一次")
        XCTAssertFalse(app.buttons["再做一次：Shelf"].exists); shot("89-再做之後")
        app.tabBars.buttons["今天"].tap(); see("第 2 次")
    }

    func testRecords() {
        launch("-demo")
        app.tabBars.buttons["紀錄"].tap(); see("完成度"); see("家人比件數"); shot("30-紀錄")
        // 點長條看那一天，放開後留著；從圖表上開始滑也能捲動
        let title = text("點長條看那一天"), chart = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.midX, dy: title.frame.maxY + 100))
        chart.tap(); XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "星期", "件裡做完")).firstMatch.waitForExistence(timeout: 4)); shot("30b-點長條")
        let tile = row("時間"), top = tile.frame.minY
        chart.press(forDuration: 0.02, thenDragTo: chart.withOffset(CGVector(dx: 0, dy: -120)))
        XCTAssertTrue(!tile.exists || tile.frame.minY < top - 50, "圖表擋住捲動"); app.swipeDown()
        app.swipeUp(); see("都在忙哪一區"); shot("31-紀錄下半"); app.swipeUp(); shot("31b-紀錄最下面"); app.swipeDown(); shot("31c-家人比較")
        for _ in 0..<3 { app.swipeDown() }
        row("時間").tap(); see("家人比時間"); shot("32-比時間")
        row("爸爸").tap(); see("篩選家人：爸爸"); shot("33-只看爸爸")
        tap("篩選區域：全部"); tap("廚房"); see("篩選區域：廚房"); shot("33b-爸爸在廚房")
        tap("清除篩選"); see("篩選家人：全部")
        row("件數").tap(); app.segmentedControls.buttons["7 天"].tap(); shot("33c-七天件數")
        tap("篩選家事：全部"); tap("洗碗"); app.swipeUp(); tap("看「洗碗」每次是誰做的"); see("多久做一次")
        // 逐件清單拿掉後，從單一家事的每日紀錄改是誰做的
        app.tabBars.buttons["家事"].tap()
        for _ in 0..<4 where !row("澆花").isHittable { app.swipeUp() }
        row("澆花").tap(); see("多久做一次")
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "星期", "小歐")).firstMatch
        for _ in 0..<4 where !day.isHittable { app.swipeUp() }
        shot("34-單一家事的每日紀錄"); day.tap(); see("復原成還沒做"); shot("35-改是誰做的")
        tap("爸爸"); tap("確定")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@", "星期", "小歐", "爸爸")).firstMatch.waitForExistence(timeout: 8)); shot("36-改完是誰做的")
    }

    func testSettings() {
        launch("-demo")
        // 標題在每個分頁的同一個高度，「＋」只在家事分頁
        var tops: [CGFloat] = []
        for t in ["今天", "家事", "紀錄", "設定"] {
            app.tabBars.buttons[t].tap()
            let title = app.staticTexts[t == "今天" ? "今天還剩 4 件" : t].firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 8)); tops.append(title.frame.midY)
            XCTAssertEqual(app.buttons["加入家事"].isHittable, t == "家事", t)
        }
        XCTAssertLessThan(tops.max()! - tops.min()!, 1, "\(tops)")
        see("家庭代碼"); shot("40-設定")
        text("爸爸").tap(); see("上傳大頭貼"); shot("44-編輯家人")
    }
}
