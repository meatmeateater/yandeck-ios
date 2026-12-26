# 研卡 YanDeck

用 SwiftUI 製作的離線單字卡 App，支援 iPhone 與 iPad。從講義收下完整片語、看圖回想，再用選擇題找出還不熟的詞。

![研卡，從講義收字到錯題重考](Preview/cover.png)

## SwiftUI 期末專題 #261

我妹需要背物理治療專有名詞，我也正在準備多益，所以做了一款可以從講義收詞、離線複習的 App。

| 課程要求 | 實作 | Demo |
| --- | --- | --- |
| TipKit | [PhraseTip 和 MissedCardsTip](YanDeck/Views/StudyTips.swift) | [選詞提示](Preview/Promo/01-select-phrase-tip.png) |
| SPM | [WrappingHStack 自動換行](YanDeck/Views/CaptureView.swift#L372-L389) | [跨行選詞](Preview/Promo/02-wrapped-phrase.png) |
| 登入 | [Supabase Auth 帳密登入](YanDeck/Services/ExampleService.swift#L115-L135) | [登入表單](Preview/Promo/03-login.png) |
| AI | [Groq 例句與翻譯](supabase/functions/example/index.ts#L48-L83) | [invoice 例句](Preview/Promo/04-ai-invoice.png) |
| SwiftData | [Flashcard 資料模型](YanDeck/Models/Flashcard.swift) | [重開後讀回筆記](Preview/Promo/05-back-invoice.png) |
| 多國語言 | [繁中與英文 String Catalog](YanDeck/Localizable.xcstrings) | [介面對照](Preview/Promo/06-language.png) |
| 特別功能 | [Supabase Edge Function](supabase/functions/example/index.ts) 和 [PostgreSQL 用量管理](supabase/migrations/20261223000100_example_quota.sql) | [請求流程](Preview/Promo/07-backend.png) |

### 操作 Demo

![研卡七項功能示範](Preview/demo.gif)

GIF 由 iPhone 模擬器操作截圖剪輯。登入表單為獨立測試，例句與儲存使用實際連線結果，最後以流程圖說明後端處理。

## 畫面與操作

| 從原文選片語 | AI 例句 | 看圖翻卡 | 圖片選擇題 |
| --- | --- | --- | --- |
| ![選片語](Preview/phrase.png) | ![例句預覽](Preview/example.png) | ![附圖翻卡](Preview/biology.png) | ![附圖選擇題](Preview/picture-quiz.png) |

1. **收字**　手打、貼上詞表、拍講義或從相簿選照片。點選 range 和 motion 就能收下整段 range of motion，另可補上縮寫 ROM、原句、來源及圖片。還沒查清楚的詞先存到「待確認」。
2. **翻卡**　點一下翻面，左右滑動切換詞卡。可以加星號、慢速朗讀或用遮罩蓋住圖上的標籤。正面圖隨題目顯示，背面圖在作答後揭曉。
3. **今日複習**　先練到期卡，再加入新詞。預設每天 4 個新詞，每輪最多 10 張。正式練習逐題儲存，當天可以接續。自由複習不限次數，不影響正式排程。
4. **選擇題**　每題有 2 至 4 個選項。答錯的詞會留在「錯題」，下一輪只考這些詞。只剩一題時，其他選項仍從原題庫抽取。首次成績與補考分開記錄。

### 介面語言與朗讀

- 在「今日」右上角打開「複習設定」，從「介面語言」選擇「繁體中文」或「English」。選擇會立即生效並保留到下次啟動。預設「跟隨系統」沿用 iOS 的 App 語言。
- 切換介面不會翻譯原本的單字與筆記。AI 例句會依介面語言附上繁中翻譯或英文解釋。
- 收字、翻卡和文字選擇題都有喇叭與烏龜按鈕，分別使用一般和慢速朗讀。朗讀依詞卡正反面的語言設定，使用裝置上的可用聲音。

[語言設定](YanDeck/App/AppLanguage.swift) · [首頁與設定選單](YanDeck/App/RootTabView.swift) · [朗讀實作](YanDeck/Services/SpeechService.swift)

### 收字時的選用功能

- 從講義選片語時，文字會隨螢幕寬度換行。較長的講義先列出 20 個詞，點「展開全文」繼續選。使用 Swift Package Manager 引入 [WrappingHStack](https://github.com/ksemianov/WrappingHStack)。
- 用 TipKit 在首次選片語，以及答錯後回到學習集時顯示提示。完成操作或關閉提示後，不再重複教學。
- 設定雲端後，可用 [Supabase Auth](https://github.com/supabase/supabase-swift) 登入並產生 AI 例句。按「產生例句」才會傳送英文詞、語言及自行勾選的詞義。結果可編輯，按「加入筆記」後仍須儲存詞卡。AI 可能出錯，請依講義核對。
- [雲端設定、免費額度與測試方式](supabase/README.md) · [伺服器函式](supabase/functions/example/index.ts) · [用量限制](supabase/migrations/20261223000100_example_quota.sql)。管理者需先建立帳號。相同裝置共用本機詞庫，登入與登出不搬移資料。

## 在 Xcode 執行

- 需要 macOS 與 Xcode。首次編譯請連網讓 Xcode 依 Package.resolved 下載套件。本專案使用 Xcode 27.0 驗證，最低部署版本為 iOS／iPadOS 18.0。
- 下載原始碼後開啟 [YanDeckFamily.xcodeproj](YanDeckFamily.xcodeproj)，選擇 **YanDeckFamily** scheme 和 iPhone 模擬器，按 ⌘R。安裝後的名稱為「研卡」。
- 實機執行請在 Signing & Capabilities 設定自己的 Team 和可用的 Bundle Identifier。也可以在未追蹤的 `Config/Local.xcconfig` 設定 `DEVELOPMENT_TEAM`。更新既有安裝時請沿用原團隊與識別碼，並先備份重要資料。
- 第一次開啟「單字庫」會匯入內建教材 9 組共 332 張，包括多益 300 張、醫學 14 張、學術閱讀 12 張與生物示例 6 張。預設不列入今日，開啟學習集的「列入今日複習」即可。也可以另選 12 張物理治療示例。

## 程式架構

| 模組 | 實作 |
| --- | --- |
| [詞卡與學習集](YanDeck/Models) | SwiftData 保存詞卡、星號、複習進度與錯題統計 |
| [講義辨識](YanDeck/Services/OCRService.swift) | Vision 辨識中英文，使用者核對後才收進詞庫 |
| [AI 例句](YanDeck/Services/ExampleService.swift) | Supabase Auth 管理登入，Edge Function 驗證使用者並呼叫 Groq |
| [操作引導](YanDeck/Views/StudyTips.swift) | TipKit 提供情境提示，[String Catalog](YanDeck/Localizable.xcstrings) 管理中英文文案 |
| [每日複習](YanDeck/Domain/FamilyStudy.swift) | 分開記錄初見、回想與補答，配合間隔複習排程 |
| [錯題重考](YanDeck/Domain/ChoiceRun.swift) | 分開管理待考詞與選項來源，排除相同解釋和同詞的其他詞義 |
| [備份與還原](YanDeck/Domain/DeckPackageCodec.swift) | 匯出個人學習集、媒體及進度，還原時另建副本 |

未設定雲端時，只有「AI 例句」無法使用。核心功能免登入，不需外部 API 金鑰。詞庫與進度存在本機，沒有跨裝置自動同步。系統字典、朗讀與翻譯視裝置語言資源而定。分享給同學可使用兩欄詞表，個人備份 `.yandeck` 另含私人筆記、圖片、錄音與進度。

## 測試

選擇 iPhone 模擬器後按 ⌘U。[單元測試](YanDeckTests) 和 [介面測試](YanDeckUITests) 涵蓋詞表匯入、圖卡、重啟續練、錯題重考、備份還原、語言切換及登入與例句流程。測試使用獨立的詞庫，雲端回應由測試程式攔截。後端另外執行 `node --test supabase/example.test.mjs`。
