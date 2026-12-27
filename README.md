# 車上歌詞（原型）

在 iPhone 用麥克風辨識車上正在播的音樂（例如 YouTube Music），再透過即時動態把同步歌詞顯示在 CarPlay。僅供個人使用。

**不需要 Mac 或付費的 Apple 開發者帳號。** 需要 iOS 26 以上的 iPhone，以及一台 Windows 電腦。

## 1. 取得 IPA
程式碼推上 GitHub 後會自動編譯。到 **Actions → 最新一次 Build IPA → Artifacts** 下載 `CarLyrics-ipa`，解壓縮得到 `CarLyrics.ipa`。

私有儲存庫使用雲端 Mac 會消耗較多免費額度；公開儲存庫免費。程式碼裡沒有任何金鑰。

## 2. 安裝到 iPhone
1. 在 Windows 從 sideloadly.io 安裝 Sideloadly，並依它的說明安裝 iTunes 和 iCloud。
2. 用傳輸線接上 iPhone，拖入 `CarLyrics.ipa`，用 Apple ID 簽署。建議另外申請一個 Apple ID 專門用來簽署。
3. **不要勾選移除 app extensions / PlugIns**，否則不會有即時動態。
4. 在 iPhone 信任憑證（設定 → 一般 → VPN 與裝置管理），並開啟開發者模式（設定 → 隱私權與安全性）。

免費簽署 7 天後到期。到期時用同一個 Apple ID 重新安裝即可，不要先刪除 app。

## 3. 設定辨識服務（擇一）
- **ACRCloud**：提供試用期。建立 Audio & Video Recognition 專案，把 Host、Access Key、Access Secret 填入 app 設定。
- **AudD**：有一次性的免費次數。把 API Token 填入 app 設定。時間只精確到秒。

免費額度用完後可能收費，請以官網為準。金鑰只存在手機上，不要寫進程式碼。

## 4. 測試
先在家裡用喇叭播音樂測試，再到車上**停車時**測試 CarPlay。按「開始」後播放音樂，約 6 到 15 秒後會出現歌詞。如果歌詞固定偏快或偏慢，用「歌詞提早」調整。

如果聲音沒有從車上喇叭出來，或音質變差，關掉「使用 iPhone 的麥克風」，停止再重新開始。

## 已知限制
- 車內噪音可能讓 app 聽不出音樂已暫停；切歌靠歌曲間的短暫停頓判斷，沒有停頓（例如無縫播放）時，要等到下一次定時辨識才會更新。
- LRCLIB 不一定有每首歌的同步歌詞。只有純歌詞時，app 會顯示整首供滑動，CarPlay 卡片則依歌曲進度估計位置，並標示「未同步」。
- 錄音期間會比較耗電，iPhone 也會顯示麥克風使用中。

## 開發
核心邏輯在 `Core/`，可在任何有 Swift 的電腦執行 `swift test --package-path Core`。Xcode 專案由 `project.yml` 產生。
