# 研卡 YanDeck

用 SwiftUI 製作的離線單字卡 App，支援 iPhone 與 iPad。從講義收下完整片語、看圖回想，再用選擇題找出還不熟的詞。

![研卡，從講義收字到錯題重考](Preview/cover.png)

## 為什麼做研卡？

妹妹念物理治療系，要記住一大堆專有名詞。我剛好在準備多益，也想把閱讀時遇到的字留下來。兩個人需要的教材完全不同，卻都希望能在通勤時離線複習，考前只練最容易忘記的字。這是我為 iOS 課程期末專題做的 App。

## 畫面與操作

| 從原文選片語 | 看圖翻卡 | 圖片選擇題 |
| --- | --- | --- |
| ![選片語](Preview/phrase.png) | ![附圖翻卡](Preview/biology.png) | ![附圖選擇題](Preview/picture-quiz.png) |

1. **收字**　手打、貼上詞表、拍講義或從相簿選照片。點選 range 和 motion 就能收下整段 range of motion，另可補上縮寫 ROM、原句、來源及圖片。還沒查清楚的詞先存到「待確認」。
2. **翻卡**　點一下翻面，左右滑動切換詞卡。可以加星號、慢速朗讀或用遮罩蓋住圖上的標籤。正面圖隨題目顯示，背面圖在作答後揭曉。
3. **今日複習**　先練到期卡，再加入新詞。預設每天 4 個新詞，每輪最多 10 張。正式練習逐題儲存，當天可以接續。自由複習不限次數，不影響正式排程。
4. **選擇題**　每題有 2 至 4 個選項。答錯的詞會留在「錯題」，下一輪只考這些詞。只剩一題時，其他選項仍從原題庫抽取。首次成績與補考分開記錄。

### 操作 Demo

<img src="Preview/demo.gif" width="310" alt="答錯兩輪，重開 App 找回錯題並答對">

錄影節選自 iPhone 12 Pro 模擬器。第一輪答對 1/2，第二輪只剩一題。離開後可從「只考錯題」找回尚未答對的字，答對後仍保留歷次作答統計。

## 在 Xcode 執行

- 需要 macOS 與 Xcode。本專案使用 Xcode 27.0 驗證，最低部署版本為 iOS／iPadOS 18.0。
- 下載原始碼後開啟 [YanDeckFamily.xcodeproj](YanDeckFamily.xcodeproj)，選擇 **YanDeckFamily** scheme 和 iPhone 模擬器，按 ⌘R。安裝後的名稱為「研卡」。
- 實機執行請在 Signing & Capabilities 設定自己的 Team 和可用的 Bundle Identifier。也可以在未追蹤的 `Config/Local.xcconfig` 設定 `DEVELOPMENT_TEAM`。更新既有安裝時請沿用原團隊與識別碼，並先備份重要資料。
- 第一次開啟「單字庫」會匯入內建教材 9 組共 332 張，包括多益 300 張、醫學 14 張、學術閱讀 12 張與生物示例 6 張。預設不列入今日，開啟學習集的「列入今日複習」即可。也可以另選 12 張物理治療示例。

## 程式架構

| 模組 | 實作 |
| --- | --- |
| [詞卡與學習集](YanDeck/Models) | SwiftData 保存詞卡、星號、複習進度與錯題統計 |
| [講義辨識](YanDeck/Services/OCRService.swift) | Vision 辨識中英文，使用者核對後才收進詞庫 |
| [每日複習](YanDeck/Domain/FamilyStudy.swift) | 分開記錄初見、回想與補答，配合間隔複習排程 |
| [錯題重考](YanDeck/Domain/ChoiceRun.swift) | 分開管理待考詞與選項來源，排除相同解釋和同詞的其他詞義 |
| [備份與還原](YanDeck/Domain/DeckPackageCodec.swift) | 匯出個人學習集、媒體及進度，還原時另建副本 |

核心功能免登入，不需外部 API 金鑰。詞庫與進度存在本機，沒有跨裝置自動同步。系統字典、朗讀與翻譯視裝置語言資源而定。分享給同學可使用兩欄詞表，個人備份 `.yandeck` 另含私人筆記、圖片、錄音與進度。

## 測試

選擇 iPhone 模擬器後按 ⌘U。開發期間在 iPhone 12 Pro 模擬器通過 [40 項單元測試](YanDeckTests) 和 [5 項介面測試](YanDeckUITests)，涵蓋詞表匯入、圖卡、重啟續練、錯題重考與備份還原。iPad 已驗證編譯，尚未完成操作測試。

開發過程使用 Codex 協助整理需求、實作與撰寫測試。
