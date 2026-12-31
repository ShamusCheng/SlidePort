# Shamus Sign：iPhone + GitHub Actions

這不是重新實作 Apple 登入，也不是一個收集 Apple ID 的雲端簽名伺服器。GitHub Actions 只進行編譯並在你明確開啟發佈時提供未個人化簽名的 IPA；手機端使用原開發者發布的 SideInstaller 完成簽名、配對、安裝與續簽。

## B：首次設定手機端簽名

1. 使用 Safari 開啟 <https://sideinstaller.net/install.html>。iOS 27+ 可使用官方 siboot / a-Shell mini 方式，不需電腦或購買企業憑證。
2. 依官方步驟安裝 a-Shell mini、WireGuard，完成 Loopback、開發者模式、Wi-Fi 及手機自己的配對。
3. 在官方 SideInstaller / siboot 中登入你的 Apple 帳號及進行雙重驗證。不要將密碼、2FA、配對檔或 p12 上傳 GitHub、傳給他人或填入本站。
4. 安裝及更新你的 Shamus 時，優先保留既有 App 並確認 App ID 相符，不要先刪除舊版。
5. 透過 SideInstaller 的 My Apps 查詢效期、手動續簽。免費 Apple 個人帳號仍受 Apple 的 App 數及七天限制，續簽需要能正常使用 Apple 驗證服務。

上游：<https://github.com/FrizzleM/SideInstaller>。其官方問題 #260 將 -20970 修復標示為 2.7.1 起；請使用官網最新版本。這不代表所有裝置與帳號均已實測。

## A：啟用 GitHub 網頁入口（只做一次）

1. 在你的 GitHub 專案選擇 Settings > Pages。
2. Build and deployment > Source 選擇 Deploy from a branch，再選 main 與 /docs，Save。
3. Actions > **Shamus Sign — Build & Publish IPA** > Run workflow。
4. 若要產生公開下載用的 IPA，選擇 main，勾選 publish_public。預設不勾選，只會產生 Actions artifact。
5. 完成後在 Pages 設定查看實際網站網址。網頁會從自己 GitHub 專案的公開 Releases 讀取最新 Shamus Sign IPA。
6. 用 iPhone Safari 開啟網頁，點「使用 SideInstaller 安裝」，並在 SideInstaller 內確認。也可下載 IPA 並手動匯入。

公開 Release 只適用於你同意公開的 IPA。此 workflow 拒絕包含 .p12、.mobileprovision 等材料的檔案，且不要求 Apple 密碼或額外的 GitHub PAT。GitHub Free 公開 repo 的標準 Actions runner / Pages 一般免費，仍需遵守 GitHub 用量與條款；避免使用付費 runner。你的原工作流程與 Shamus 程式不被修改。

## C：仍有的限制

iPhone 沒越獄、免費 Apple 帳號的七天限制不會因為換成 GitHub Pages、MDM 或 SideInstaller 而自動消失。Shamus 自身作為容器可在相容範圍內承載多個 App，外層 Shamus 仍需要有效簽名。其分發版使用的擴充功能、App ID、資料保留與實機安裝須在自己的 iPhone 測試；新版簽名引擎也可能受 Apple 登入變更影響。

## 還原

停用 GitHub Pages 或移除新增 workflow 即可停止入口；舊工作流程與原專案不受影響。若曾公開 IPA，需從 Releases 移除該資產，但已下載的公開副本無法收回。
