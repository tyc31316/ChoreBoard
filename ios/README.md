# 歐拉做家事 iOS app

用 SwiftUI 寫的原生版，功能和網頁版相同，讀寫同一個 Firebase。網頁版（`public/`）維持原樣，不再更新。

需要 Xcode 26.2 以上，支援 iOS 17 以上的 iPhone 和 iPad。

## 第一次執行

1. 用 Xcode 打開 `ios/ChoreBoard.xcodeproj`，等左側的 Firebase 套件下載完。
2. 上方選一台 iPhone 模擬器，按執行（⌘R）。

第一次打開時輸入原本的家庭代碼，就會看到現有的資料。

## Firebase 設定

`ios/ChoreBoard/GoogleService-Info.plist` 是 Firebase 的 app 設定，和 `public/config.js` 一樣本來就會公開，保護資料的是 `firestore.rules`。
軟體包 ID 是 `com.tyc31316.choreboard`；如果在 Xcode 改了它，要到 Firebase 主控台重新登記並換掉這個檔案。

拿掉這個檔案，app 會變成試用模式，資料只存在那台裝置。

## 裝到自己的 iPhone

在 Xcode 的 ChoreBoard target → Signing & Capabilities 選自己的 Team，接上手機後按執行。
免費帳號裝的 app 7 天後要重裝；要長期給家人用或上架，需要 Apple Developer Program。

## 程式結構

- `Core/`：排程與統計規則，對應網頁版的 `logic.js`
- `Data/`：試用模式與 Firebase 的存取
- `AppModel.swift`：所有會改資料的動作
- `UI/`：畫面
- `Widget/`：widget 的畫面、按鈕，以及和 app 共用資料的方式
- `../ChoreBoardWidgets/`：widget 擴充功能本身

widget 是另一個程式，透過 App Group（`group.com.tyc31316.choreboard`）和 app 共用家庭代碼與最近一次的資料。
為了省記憶體，它用 REST API 連 Firestore，不載入整套 Firebase。系統大約每 30 分鐘讓它更新一次；在 app 裡或 widget 上操作時會馬上更新。

「每幾天」（`repeat` 是 `interval`）只有 app 有。網頁版會把它當成一次性家事，只看 `date`，所以 app 每次做完都會把 `date` 改成下次的日期。

資料欄位和網頁版共用，改名或刪除欄位會讓還在用網頁版的家人看不到資料。

## 測試

在 Xcode 按 ⌘U。排程規則的測試會同時執行 `public/logic.js`，確認兩邊結果一樣。
同步測試需要先在專案根目錄啟動 Firebase 模擬器（需要 Java 21），沒有啟動就會略過：

    cp ios/firebase.emulators.json firebase.emulators.json
    npx firebase-tools emulators:start --project demo-choreboard --config firebase.emulators.json

推上 GitHub 時也會自動跑全部測試。
