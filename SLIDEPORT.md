# SlidePort 原生容器開發版

2026-12-18 小白點版。移除舊版底部橫條與長按關閉手勢。此份為尚未通過 Xcode 編譯或實機驗證的原始碼。這是 LiveContainer 的衍生版本，保留原生主程式和 LiveProcess，不需要另裝原版。此專案不包含登入資料、裝置簽章或第三方 App。未驗證 iOS 27.2.1、Pinterest、Pokémon GO。

## 建置

在 Mac 使用完整 Xcode，原專案工作流程指定 27.2。於此資料夾執行 `bash Build-SlidePort.command`。需能連線下載 Swift 套件。成功時會在這個資料夾產生 SlidePort.ipa，該檔仍需由安裝工具重新簽署。請保留 LiveProcess 擴充功能。

另一個選項是把解壓後的專案放到自己的 GitHub 儲存庫根目錄，保留隱藏的 .github 資料夾與 litehook 原始碼。於 Actions 手動執行 Build SlidePort。macOS 執行器必須有 Xcode 27.2，若無則不會產出 IPA。請先確認帳戶可用的免費額度。本版移除上游的自動發行流程，僅手動建置，不自動發布。不要上傳憑證、個人 IPA 或登入資料。

## 使用與驗收

1. 將可信任、具使用權的相容測試 App 匯入，設為 Shared App。支援的共享 App 預設走多工模式，個別設定可覆寫。非共享與經典啟動不具此切換列。
2. 開啟 A，拖動小白點到順手的位置，鬆開後自動靠左或右。輕點白點，選「回到列表」，再開啟 B。點白點選「上一個 App」或「下一個 App」，按開啟順序循環。按「關閉目前 App」須確認才會關閉。這是容器內的全螢幕介面，iOS 只會看到一個容器，背景執行及保留狀態由系統決定。
3. 長按 App 選「加入主畫面」中的「複製啟動網址」。在 Apple 捷徑中新增 URL，貼上網址並接上「打開 URL」，試跑後再加入主畫面。每個 App 或分身需各建一次。使用 slideport 專用網址，避免原版共用的 livecontainer 網址衝突。測試冷啟動和已開啟時的切換，確認沒有重複啟動。
4. 測試只有一個 App、最後一頁循環、關閉其中一頁、橫豎切換及系統回收後再啟動。先用不含敏感資料的自製 App。沿用上游的共享資料設計，容器內不同 App 沒有各自完整的 iOS 沙盒。不要放入不可信的 IPA。原版存檔不會自動遷移，請保留原始資料。

## 來源與改動

- https://github.com/LiveContainer/LiveContainer/tree/5c4900e1f20d802c043646f55c93c66dcd131db0 ，原始版本 3.8.15。沿用 AGPL-3.0，授權見 LICENSE。上游名稱及原始作者資訊保留於 README.md。
- litehook 原始碼來自 https://github.com/LiveContainer/litehook/tree/a7e9f599d7f0b3d77008ad62bf10cb10dab6eca9 ，授權見 litehook/LICENSE。
- 變更 iPhone 視窗裝飾、頁面切換、共享 App 多工預設值與設定頁、捷徑網址、顯示名稱、主程式與擴充識別碼、對應儲存群組名稱及建置流程。基於原版容器保留相容性限制。散布時請一併提供對應原始碼和授權。
