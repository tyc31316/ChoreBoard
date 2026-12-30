# 歐拉做家事

全家共用的家事清單，可安裝到手機主畫面。`public/config.js` 是 `null` 時為試用模式，資料只存在單一裝置。

## 開啟全家同步

1. 到 https://console.firebase.google.com 建立專案（免費的 Spark 方案即可）。
2. **Authentication** → 登入方式 → 啟用「匿名」。
3. **Firestore Database** → 建立資料庫，選正式版模式。
4. Firestore 的「規則」分頁：貼上 `firestore.rules` 的全部內容並發布。
5. 專案設定 → 新增網頁應用程式 → 把 `firebaseConfig` 貼進 `public/config.js`。
   這組設定本來就會公開在網頁裡，保護資料的是第 4 步的規則。

## 上線

需要較新的 Node.js（建議 20 以上）。在這個資料夾執行：

    npx firebase-tools login
    npx firebase-tools deploy --project 你的專案ID

完成後會得到 `https://你的專案ID.web.app`。

## 家人加入（順序很重要）

1. iPhone 用 Safari 打開網址 → 分享 → 加入主畫面。
2. **從主畫面的圖示打開**，再輸入家庭代碼。

iPhone 的主畫面 app 和 Safari 不共用資料，先在 Safari 加入的話，要在 app 裡再輸入一次代碼。

## 安全

知道 12 碼家庭代碼的人，都能查看和修改這個家庭的資料。請只傳給家人。
