# 研卡的雲端例句設定

核心功能可在沒有任何帳號或金鑰的情況下執行。啟用例句需要一個 Supabase Free 專案、一個 Groq Free 帳號，以及一組由管理者建立的研卡帳密。家人只需研卡帳密，無需申請開發者帳號。

## 一次性設定

1. 在 [Supabase Dashboard](https://supabase.com/dashboard) 建立專用的 Free 專案。選擇自己的組織，資料庫密碼請自行保存。保持 Email 登入啟用，在 Authentication 關閉 Allow new users to sign up 和 Anonymous sign-ins。不要把這份 SQL 套用到共用或已有其他資料的專案。
2. 開啟 SQL Editor，執行 [每日額度 SQL](migrations/20261223000100_example_quota.sql)。它建立獨立的用量表與只有服務端角色能呼叫的預約函式。這份程式沒有上傳研卡詞庫或進度的路徑。
3. 在 [Groq Console](https://console.groq.com/keys) 建立專用 API key。直接到 Supabase 的 Edge Functions → Secrets 存成 `GROQ_API_KEY`。不要將此值貼進聊天室、iOS 專案、函式原始碼、截圖或 GitHub。其餘 Supabase 金鑰由託管環境提供。[官方密鑰說明](https://supabase.com/docs/guides/functions/secrets)
4. 依 [Dashboard 部署說明](https://supabase.com/docs/guides/functions/quickstart-dashboard) 建立名為 `example` 的 Edge Function。把 [index.ts](functions/example/index.ts) 整份貼到編輯器，保留 JWT 驗證。也可以在這個 repo 根目錄使用已登入的 CLI 執行 `supabase functions deploy example --project-ref 專案代碼`。不要使用停用驗證的旗標。託管專案設定仍需完成第 1 步。
5. 在 Authentication → Users → Add user → Create new user 建立自己、家人與展示用 Email 帳號，為受信任的使用者勾選 Auto Confirm User。只有已確認的非匿名帳號可以取得例句。請用私人管道交付各自密碼。此版由管理者協助重設密碼。
6. 在專案 Connect 或 Project Settings 找到 project ref（網址 https:// 後、.supabase.co 前的 20 個字元）與 **Publishable key**。在現有 `Config/Local.xcconfig` 最後附加兩行。保留原來的 DEVELOPMENT_TEAM、Bundle ID 和簽署設定。不需要修改 Info.plist 或加入 Groq 金鑰。

```xcconfig
YAN_SUPABASE_REF = 這裡換成專案代碼
YAN_SUPABASE_PUBLISHABLE_KEY = sb_publishable_這裡換成公開金鑰
```

7. 重新編譯。從「收字」填寫英文詞，按「AI 例句」登入。也能從「今日」右上方「複習設定」底部登入和登出。沒看到登入欄位時，先確認專案代碼、公開金鑰格式及 Build.xcconfig 是否載入 Local.xcconfig。切勿填入 sb_secret、service_role 或 Groq 私鑰。

## 實機驗收

- 收下 invoice，登入後先不勾選詞義，確認預覽後生成。先試取消，確認詞義與筆記未變。再生成、修改、加入筆記並存卡，在背面核對。重開 App 確認仍可用，再登出檢查詞庫未消失。
- 測一次錯誤密碼和斷網。若權限被拒，檢查帳號是否確認及專案與函式所在位置是否一致。後端用量查詢失敗會拒絕生成，請檢查 SQL 及 Edge Function 設定，保留登入檢查。
- 目前使用 [Groq 免費方案列出的模型](https://console.groq.com/docs/rate-limits) openai/gpt-oss-20b。只啟用免費方案。台北時間每天每人 10 次、專案合計 50 次，送往模型前計次，模型失敗亦可能耗用次數。服務商的限制可能更低。沒有自動轉付費或更換模型。展示前先檢查 [Supabase 免費專案](https://supabase.com/pricing) 是否暫停。
- 只送出詞、勾選的詞義與語言。請勿送出病歷或個人資料。參閱 [Groq 資料處理](https://console.groq.com/docs/your-data)。同一裝置的研卡帳號共用本機詞庫，登入只控制雲端例句。工作階段保存在 Keychain。未連線時登出會清除本機工作階段，遠端撤銷可能要等憑證失效。
- 測試模型品質時由兩個帳號各取一組，每個詞只記第一次答案。物理治療組可測 range of motion、abduction、adduction、flexion、extension、pronation、supination、gait、ROM、balance。多益組可測 invoice、charge、receipt、shipment、refund、appointment、contract、branch、reserve、issue。多義詞先勾選指定詞義。每組至少 9/10 自然且符合詞義，不能有相反動作混用或醫療建議。請用課本核對。

## 離線測試

在專案根目錄以 Node 24 以上版本執行 `node --test supabase/example.test.mjs`，使用攔截的網路回應驗證函式邏輯，不需帳號。Xcode 的 ExampleTests 另測試真實 Swift Auth SDK 搭配模擬傳輸的登入、重建服務後恢復工作階段、登出、例句回應與筆記保留。以上測試不會呼叫正式雲端模型。
