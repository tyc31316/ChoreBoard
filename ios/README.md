# 歐拉做家事 iOS app

用 SwiftUI 寫的原生版，功能和網頁版相同，讀寫同一個 Firebase。網頁版（`public/`）維持原樣，不再更新。

需要 Xcode 26.2 以上，支援 iOS 17 以上的 iPhone 和 iPad。

## 第一次執行

1. 用 Xcode 打開 `ios/ChoreBoard.xcodeproj`，等左側的 Firebase 套件下載完。
2. 上方選一台 iPhone 模擬器，按執行（⌘R）。

這時是**試用模式**，資料只存在那台裝置。要和家人同步，再做下一段。

## 接上全家同步

1. 到 [Firebase 主控台](https://console.firebase.google.com/project/chore-board-71ed4/settings/general) 的「您的應用程式」新增 Apple 應用程式。
   軟體包 ID 填 `com.tyc31316.choreboard`。登記後不能改，想換名字請先在 Xcode 的 Signing & Capabilities 改好。
2. 下載 `GoogleService-Info.plist`，放進 `ios/ChoreBoard/` 資料夾。其餘步驟（加入 SDK 等）都可以略過。
3. 重新執行，輸入原本的家庭代碼，就會看到現有的資料。

資料庫和 `firestore.rules` 不用改。

## 裝到自己的 iPhone

在 Xcode 的 ChoreBoard target → Signing & Capabilities 選自己的 Team，接上手機後按執行。
免費帳號裝的 app 7 天後要重裝；要長期給家人用或上架，需要 Apple Developer Program。

## 程式結構

- `Core/`：排程與統計規則，對應網頁版的 `logic.js`
- `Data/`：試用模式與 Firebase 的存取
- `AppModel.swift`：所有會改資料的動作
- `UI/`：畫面

資料欄位和網頁版共用，改名或刪除欄位會讓還在用網頁版的家人看不到資料。

## 測試

在 Xcode 按 ⌘U。排程規則的測試會同時執行 `public/logic.js`，確認兩邊結果一樣。
同步測試需要先在專案根目錄啟動 Firebase 模擬器（需要 Java 21），沒有啟動就會略過：

    cp ios/firebase.emulators.json firebase.emulators.json
    npx firebase-tools emulators:start --project demo-choreboard --config firebase.emulators.json

推上 GitHub 時也會自動跑全部測試。
