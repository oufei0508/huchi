# 食記（Claude 版）1.1.0 測試與建置報告

日期：2026-10-06。1.1.0 在 1.0.0 之上新增「Claude 訂閱」分析來源並保留「GPT 訂閱」；其餘功能、資料庫結構與備份格式不變。本報告只記錄**實際執行過**的檢查與其結果，並明確區分三種層級：

- **已實測**：在這台電腦或 Android 模擬器上真的跑過。
- **以模擬端點測試**：程式邏輯跑過，但對方（OpenAI、Google）是測試用的假端點。
- **未驗證**：需要你本人的帳號或外部設定，開發時無法進行。

## 1.16.0 聊天直接記錄、常吃組合、新版提醒、Google 正式發布（2026-12-22）

**改了什麼**：聊天回答下方的「記到今天」（`ChatRecordPage`，用聊天的同一個來源把那則回答列成清單，核對後寫入；清單元件 `FoodDraftEditor` 與 AI 頁共用，寫入改成單一交易）；常吃組合（`MealCombo`、資料庫第 5 版 `meal_combos`）；新版提醒（`UpdateCheck` 讀 GitHub 的 latest release，網址固定、不下載不安裝）；`SupportCard`（贊助網址 `AppInfo.sponsorUrl` 為空時不顯示，目前就是空的）；聊天裡自己的訊息改用對比足夠的文字色。

**測試**：`flutter analyze` 無問題；`flutter test` 185 項通過（1 項需真實 Claude Code，預設略過）。新增 `test/combo_update_support_test.dart`（同名取代、使用後排最前、損壞資料被拒絕、備份與舊備份、版本號比較、異常回應與離線不誤報、關閉後不連網、贊助連結只接受 https）與畫面測試（問 → 記到今天 → 取消不寫入 → 再記一次寫入；錯誤可重試；純建議的回答不當成錯誤；存組合 → 從表單加入 → 改名 → 刪除；新版提醒的略過與關閉）；舊資料庫升級測試涵蓋第 5 版。

**真實模型**：經 App 的 Claude 訂閱來源（haiku）把一則鹹水雞的回答列成清單，三項的份量與熱量都和回答一致（「20-30 kcal」取 25）；純建議的回答正確判斷為沒有可記錄的食物。

**實際操作**（Android 36 模擬器，AI 回覆為預設文字）：存組合、從表單整組加入、聊天記到今天、新版提醒、贊助卡（以範例網址建置）逐頁截圖檢查。把第 4 版資料庫（105 筆食物）放進 App 開啟後升到第 5 版，資料完整。

**Google**：同意畫面由「測試」改為「實際運作中」。控制台顯示應用程式未要求敏感或受限制的範圍，不需要驗證。首頁與隱私權政策放在 GitHub Pages，網站擁有權已在 Search Console 驗證。**品牌驗證尚未通過**（Google 說明擁有權要等最多 24 小時同步），在那之前登入畫面不會顯示「狐吃」這個名稱，不影響登入。

**未驗證**：截圖檢查後又調整了聊天文字色與「寫入餐別」上方間距，這兩處由自動測試與建置把關，沒有重新截圖；非測試名單的 Google 帳號實際登入；正式發布後授權超過 7 天仍有效（依 Google 文件，7 天限制只適用於測試狀態）；手機上以 GPT 訂閱實際按「記到今天」。

## 1.15.1 授權與 Google 密鑰（2026-12-22）

- 程式碼採 MIT（`LICENSE`），小狐狸的圖保留所有權利（`LICENSE-ART.md`）；App 內新增授權頁，畫面測試確認可以開啟。
- 電腦版 OAuth 用戶端新增一組密鑰並改用新的。以無效的授權碼向 Google 權杖端點測試：新密鑰回 `invalid_grant`（密鑰有效），偽造的密鑰回 `invalid_client`。
- 建置腳本不再把電腦版密鑰交給 Android；逐檔解開安裝檔確認 APK 內沒有任何電腦版密鑰，Windows 版只有新的那組。
- `flutter analyze` 無問題；`flutter test` 174 項通過（1 項需真實 Claude Code，預設略過）。
- **未驗證**：用新密鑰在 Windows 實際走完一次 Google 登入；Android 這一版實際登入 Google（登入程式沒有改動，只是少帶用不到的設定）。

## 1.15.0 每週平均與聊天讀取紀錄（2026-12-22）

**改了什麼**：`WeekReport`（週一到週日、只平均有紀錄的日子、今天預設不算）、`WeekCard`（首頁、飲食頁「更多」、趨勢頁共用）；`ChatContext.build` 整理今天與昨天的項目、前 7 天每日合計、週平均、運動給聊天，並在提示詞說明這些是可直接引用的實際紀錄。今天最多列 30 筆、昨天 15 筆，合計一律完整。

**測試**：`flutter analyze` 無問題；`flutter test` 173 項通過（1 項需真實 Claude Code，預設略過）。新增 `test/week_chat_context_test.dart`（跨年週界、空白日與今天的處理、前一週不混入、當週體重與運動、聊天內容含每一項食物且不含體重體脂、超長日截短）與兩項畫面測試（360 px 寬首頁→每週平均→含今天；聊天送出的內容含剛記的食物）。

**可讀性與排版**：逐頁截圖檢查淺色、深色與 1.3 倍字體後修正。量到的對比：選中分頁圖示 1.6 → 4.5 以上、粉色按鈕文字 4.6 → 6 以上、彩色文字最低 2.25 → 4.5 以上；`test/theme_test.dart` 會持續檢查。三年資料（6575 筆食物）下，首頁算兩週平均約 1.1 ms。

**實際操作**（Android 36 模擬器）：正式版由 1.13.0 直接升級到 1.15.0 後可正常開啟；另以除錯版載入兩週示範資料，首頁顯示「本週平均 2157 kcal／天（1 天）」，點進去本週、上週（7 天平均 2241 kcal）數字與圖表正確。

**真實模型**：以示範資料經 App 的 Claude 訂閱來源（haiku）問「我今天吃了哪些東西？昨天呢？這週和上週平均多少熱量？」，今天 4 筆、昨天 7 筆與兩個週平均都引用正確；它把「前 7 天」與「上週」當成同一段時間而多提一句數字不合，因此兩個週平均都補上日期範圍（補上後未再用真實模型重問）。

**未驗證**：手機上登入 GPT 訂閱後的實際回答（模擬器沒有登入帳號）。

## 1.14.2 趨勢併入體態（2026-12-05）

**改了什麼**：新增 `BodyTabs`（體態分頁內的「紀錄／趨勢」兩個子分頁，不可左右滑動以免和圖表拖曳衝突）；導覽剩首頁、飲食、體態、運動、AI、我的。

**測試**：`flutter analyze` 無問題；`flutter test` 162 項通過。版面測試確認底部只有 6 個分頁、沒有「趨勢」；趨勢資料測試改為從體態的子分頁進入（手機與桌面）。

## 1.14.1 手機底部精簡（2026-12-05）

**改了什麼**：手機快速按鈕列移除「AI 分析」（與 AI 分頁相同）。

**測試**：`flutter analyze` 無問題；`flutter test` 162 項通過。版面測試改為確認快速列只有兩個按鈕。

## 1.14.0 運動紀錄與訓練菜單（2026-12-05）

**改了什麼**：新增 `workouts`、`workout_plans` 兩個資料表（schema 4，舊資料庫原地升級）；`lib/features/workout/`（運動分頁、拍照讀取、紀錄確認／編輯、菜單清單／編輯、AI 排菜單）。AI 功能走既有的 `AiProvider.chat`，GPT 與 Claude 兩個來源不用另外改；回覆經 `WorkoutAi.parseReading`／`parsePlan` 驗證，數值超出範圍就報錯不採用。AI 結果記在 `ai_analyses`（`workout_photo`、`workout_plan`），按儲存才寫入紀錄。器材描述存在設定 `gym_equipment`（最多 500 字）。

**測試**：`flutter analyze` 無問題；`flutter test` 162 項通過（1 項需真實 Claude Code，預設略過）。新增 `test/workout_test.dart`（存取與依日歸檔、壞資料拒收、備份還原含舊備份、跑步機結算解析、不合理數值拒收、菜單解析、提示詞含安全規則、消耗估算、器材設定、隱藏欄位清除）；`chat_store_test` 的升級測試涵蓋第 4 版；畫面測試新增三項：照片讀取→核對→儲存（首頁同步顯示）、手動新增→編輯→刪除、AI 排菜單→儲存→照菜單勾選記錄；各分頁版面測試加入「運動」。

**尚未驗證**：真實 GPT／Claude 讀取跑步機照片與排菜單的品質、手機上 7 個分頁的實際觀感，需要在手機上試用。

## 1.13.2 聊天優化（2026-11-25）

**改了什麼**：`AiPrompts.chatPrompt` 由新往舊放入對話，較早的每則最多 600 字、對話部分最多約 6000 字，超過的較舊訊息省略並註明；最新一則一定完整。串流時若畫面在底部附近（80 px 內）就跟著捲動。`_ChatDayPage` 的讀取只做一次。

**測試**：`flutter analyze` 無問題；`flutter test` 150 項通過（1 項需真實 Claude Code，預設略過）。`chat_text_test.dart` 新增：21 則長對話只送出較新的部分並註明省略、最新問題完整、短對話不變且順序正確。

**尚未驗證**：串流自動捲動需在手機上實際聊天確認。

## 1.13.1 修正：聊天顯示 Markdown 符號（2026-11-24）

**問題**（你在手機上回報，截圖中 GPT 訂閱的聊天已實際可用）：小狐狸的回覆出現許多 `**`，因為模型用了 Markdown 粗體，聊天泡泡把符號原樣顯示。

**修正**：聊天泡泡把 `**…**` 顯示成粗體、`#` 標題顯示成粗體並去掉符號、`-`／`*` 條列換成「・」、分隔線與反引號去掉，落單的 `**` 直接消失；「拿去分析記錄」帶出純文字。聊天指示也改為要求純文字、條列用「・」。

**測試**：`flutter analyze` 無問題；`flutter test` 149 項通過（1 項需真實 Claude Code，預設略過）。新增 `test/chat_text_test.dart`：以截圖同樣格式的回覆驗證沒有符號、粗體範圍正確、條列換成「・」、落單符號消失、帶出的純文字沒有符號、聊天指示要求純文字。

**已實際驗證（你的手機）**：GPT 訂閱登入、聊天、人設口吻、今天剩餘額度帶入回答。

## 1.13.0 更新：定時提醒、掃條碼（2026-11-24）

**掃條碼**
- 新增飲食時，食物名稱欄右邊有「掃條碼」。手機開相機掃描（EAN-13／EAN-8／UPC），掃不到可改手動輸入；電腦直接手動輸入。
- 先查自己的食品庫：之前存過這個條碼就直接帶入，不連網。查不到才問 Open Food Facts（只送條碼號碼，User-Agent 為一般的 `Huchi/版本`，不含個人資料），把每 100 g／ml 的營養換算成一份（包裝有標示份量就用那一份，否則 100）；只有 kJ 時換算成 kcal；鈉換算成 mg。
- 找不到時提示手動輸入或用 AI 讀營養標示；存檔後條碼記在食品庫，下次就找得到。
- 資料庫升到第 3 版（`food_presets.barcode` 與索引），舊資料庫自動升級，舊備份可還原，損壞的條碼值會被拒絕。

**定時提醒（Android）**
- 「我的 → 設定」新增「提醒」：早餐 08:00、午餐 12:30、晚餐 19:00、量體重 07:30，各自開關並可改時間。第一次開啟時才詢問通知權限，拒絕就不開。
- 每天重複；用不精確排程（省電時可能晚幾分鐘），所以不需要精確鬧鐘權限；重開機、App 更新後自動恢復。通知標題與內容用 AI 人設的名字與稱呼。
- 電腦版顯示「不支援提醒」。

**Android 權限變更**：新增 `CAMERA`（掃條碼）、`POST_NOTIFICATIONS`、`RECEIVE_BOOT_COMPLETED`、`VIBRATE`（提醒）。

**模擬器實測**（Android 16，release APK）：
- 提醒：打開「早餐」→ 跳出系統通知權限 → 允許 → 開關變成開啟，`dumpsys alarm` 出現狐吃的排程（隔天 08:00 台北時間）。實際跳出通知的那一刻沒有等。
- 掃條碼：按「掃條碼」→ 相機權限 → 允許 → 掃描畫面開啟並顯示相機。模擬器相機看不到真的條碼，所以改用「手動輸入」測試真實的 Open Food Facts 查詢：5449000000996 帶入「可口可樂 經典原味」、330 ml、145.2 kcal、碳水 36 g。
- 建置：`flutter_local_notifications` 23 要求 compile SDK 37，已安裝 Android SDK Platform 37（目錄 `android-37.0`，另建 `android-37` 連結讓建置工具找得到），App 改用 compile SDK 37 編譯，target SDK 不變。
- APK 變大約 7 MB（arm64：23.7 → 30.4 MB），是掃條碼辨識模型（ML Kit）直接包在 App 裡。

**測試**：`flutter analyze` 無問題；`flutter test` 145 項通過（1 項需真實 Claude Code，預設略過）。新增：Open Food Facts 回應解析（中文名加品牌、ml、份量換算、鈉 mg、只有 kJ）、找不到與缺營養、請求只含條碼、存檔記住條碼並跟著備份、提醒時間存取與損壞值、開提醒要權限且通知用人設稱呼、拒絕權限不開、關閉後不排程、第 2→3 版資料庫升級；畫面測試在電腦版輸入條碼、帶入、存檔，第二次不連網直接從食品庫帶入。

## 1.12.0 更新：AI 人設（2026-11-24）

**變更**
- 「我的」頁新增「AI 人設」卡片，進入後可設定：角色名字、怎麼叫你、角色自稱、個性（嘴硬小惡魔／溫柔鼓勵／專業營養師／簡潔直接／自訂描述 300 字內）、吐槽程度（不吐槽／偶爾／愛吐槽）、回答長度（簡短／一般／詳細）、頭像（小狐狸／自己的圖片／不顯示）、飲食偏好與限制（8 個標籤加 200 字備註）。上方即時預覽首頁會說的話；未儲存就離開會先確認；「恢復預設」回到小狐狸但保留飲食設定。
- 聊天的 AI 指示改由人設組成；飲食限制要求推薦時遵守。「不評論身材、外表、體重」「不做醫療診斷（含過敏反應）」兩條放在最後並註明優先於所有設定，包括自訂個性。
- 首頁對話泡泡依個性有四組台詞，並代入名字與稱呼；「嘴硬小惡魔」把吐槽設成「不吐槽」時改用溫和台詞。
- 頭像在首頁、聊天、AI 頁、空白畫面與「我的」都會跟著換；App 圖示與標題列圖示仍是小狐狸。自己的圖片會縮成 160 px 寬的 PNG（上限 160 KB），存在設定裡並跟著備份。
- 人設存在設定（`persona_*`），舊設定與舊備份沒有這些值時就是小狐狸；損壞的值會被拒絕。

**測試**：`flutter analyze` 無問題；`flutter test` 136 項通過（1 項需真實 Claude Code，預設略過）。新增 `test/persona_test.dart`：設定存取、舊資料預設、6 種損壞值被拒；聊天指示含名字、稱呼、自訂描述、不吐槽、簡短、飲食限制，且固定規則在自訂描述之後；首頁台詞代入稱呼、預設台詞不變、不吐槽時不吐槽。畫面測試：改名為小貓、稱呼主人、選溫柔鼓勵與蛋奶素、儲存後「我的」與 AI 頁標題改變、聊天指示帶入新人設。

**未驗證**：在實機上選自己的圖片當頭像（模擬器測過的只有挑選流程的程式路徑）；實際 AI 是否完全照人設說話。

## 1.11.1 修正與整理（2026-11-24）

- 「我的」頁目標日期改為只顯示年月日（原本含星期，在手機上被截斷成「2027/2/22（…」，是在拍 README 截圖時發現的）。
- 專案整理：新的 README（截圖、功能、建置、架構、隱私、限制）、`CHANGELOG.md`，詳細文件移到 `docs/`；新增 `tool/make_demo_db.dart` 產生截圖用示範資料。
- 程式行為除上述日期顯示外沒有變更。

## 1.11.0 更新：聊天依日期存檔（2026-11-24）

**變更**
- 每次問答成功後，問題與回覆一起存進資料庫，歸在當天（依你設定的換日時間）。重開聊天室會接著今天的對話；右上角「聊天紀錄」列出每一天（問題數與文字大小），點進去可看當天全文。
- **容量**：只存文字；照片不存，只記「附了幾張」；失敗的錯誤訊息不存；刪除是真的刪掉，不留墓碑資料。一般一則問答約 1–2 KB。可刪除今天、某一天或全部的對話（都會先確認）。
- 資料庫結構升到第 2 版，新增 `chat_messages` 資料表；舊資料庫第一次開啟時自動加表，原有資料不動。
- 聊天紀錄包含在 JSON 備份、雲端備份與手機自動備份中；之前做的備份沒有這張表，照樣可以還原。新增聊天也會觸發雲端自動同步。

**測試**：`flutter analyze` 無問題；`flutter test` 132 項通過（1 項需真實 Claude Code，預設略過）。新增 `test/chat_store_test.dart`：依日期存取與排序、只存照片張數、日期清單的數量與位元組、刪除不留資料、備份含聊天且可還原、舊備份（無聊天表）可解析、損壞的聊天資料被拒、第 1 版資料庫自動升級；畫面測試加上重開聊天室會接著今天的對話、聊天紀錄列出當天。

## 1.10.0 更新：「問小狐狸」聊天室（2026-11-24）

**變更**
- AI 頁新增「問小狐狸」卡片，按「開始聊天」開啟聊天室，可以連續追問（例如鹹水雞、滷味、便當怎麼點、各多少熱量），每次最多附 2 張照片（拍照或相簿）。沒有對話時有三個建議問題可以直接點。
- 每次提問會一起送出：小狐狸的角色與分寸（不評論身材、吃超過時溫和建議、不做醫療診斷、數字是估計）、你今天的熱量／蛋白質／脂肪／碳水已吃與目標、最近 20 則對話。
- GPT 訂閱的回覆會邊產生邊顯示；Claude 訂閱一次顯示完整回覆。
- 小狐狸每則回覆下方有「拿去分析記錄」：回到 AI 頁並把內容填進「食物分析」描述，仍需按「開始分析」並確認才會寫入。聊天本身不寫任何紀錄。
- 對話只在聊天室開著時保留；失敗時顯示原因並可「重試」。

**測試**：`flutter analyze` 無問題；`flutter test` 128 項通過（1 項需真實 Claude Code，預設略過）。新增：ChatGPT 聊天請求邊收邊顯示、請求內含角色規則與今天的額度與照片；手機上點建議問題、回覆顯示、追問時帶上前文、「拿去分析記錄」帶回描述且不寫入紀錄。

**未驗證**：實際用你的 ChatGPT／Claude 訂閱聊天。

## 1.9.0 更新：「我的」分頁（2026-11-24）

**變更**
- 底部最後一個分頁從「設定」改為「我的」。上方依序是：
  - **帳號卡片**：Google 帳號與自動同步狀態，點一下捲到雲端備份區。
  - **目標**：目標體重、目標日期。
  - **身體資訊**：身高、體重（最新一筆，點一下可新增）、年齡（存出生年）、性別、活動量。
  - **指標·能量**：BMI（附衛福部國民健康署成人分級）、基礎代謝（Mifflin–St Jeor）、每日消耗（基礎代謝 × 活動係數）。
  - **目標計畫**：有目標體重與日期時，算出平均每週變化與建議每日攝取（每公斤約 7700 kcal）。速度太快時（每週減超過體重 1%、低於基礎代謝、每週增加超過 0.5 kg）顯示紅字建議延後日期，並停用套用按鈕；否則可按「套用為每日熱量目標」，蛋白質、脂肪、碳水依原比例一起調整。
  - 原本的設定內容都在下方「設定」標題之後，功能不變。
- 資料還沒填齊時，小狐狸會說明還缺哪些。
- 這些資料存在設定裡（`body_sex`、`body_birth_year`、`body_activity`、`target_weight_kg`、`target_date`），會跟著 JSON 與雲端備份；舊備份沒有這些值時視為未設定。

**測試**：`flutter analyze` 無問題；`flutter test` 126 項通過（1 項需真實 Claude Code，預設略過）。新增：基礎代謝與每日消耗的公式（男女各一）、目標計畫的每日攝取與每週速度、太快時的警告、日期已過不給計畫、這些設定的存取與舊備份相容、損壞值被拒絕；以及「我的」頁的手機操作（選性別、顯示 1649／2556 kcal、套用建議熱量 2171 kcal）。

## 1.8.0 更新：Google 雲端硬碟自動同步（2026-11-24）

**Google Cloud 設定**：建立專案 Huchi、啟用 Google Drive API、設定同意畫面（App 名稱「狐吃」、外部使用者、支援與聯絡信箱為開發者信箱）、資料存取權加入 `openid`、`userinfo.email`、`drive.appdata`（三者都列在「非機密範圍」）、測試使用者加入開發者帳號，並建立三個 OAuth 用戶端：Android（`dev.oufei.huchi` + release 簽章 SHA-1 `83:21:6B:…:8D:98`）、網頁應用程式（給 Android 當 serverClientId）、電腦版應用程式（Windows）。
- **沒有完成**：發布狀態仍是「測試」。改成正式發布需要在「品牌」頁填首頁與隱私權政策網址（須在你擁有的網域），目前沒有，所以授權約 7 天會失效、需重新登入。

**App 變更**
- 用戶端 ID 在建置時寫入（`--dart-define-from-file=tool/google_oauth.local.json`），有內建設定時，設定頁不再出現「Google 雲端設定」，只有「使用 Google 帳號登入」。
- 登入後出現「自動同步至 Google 雲端硬碟」開關：紀錄變動後約 20 秒自動上傳一份備份，App 切到背景時立即上傳；內容和上次相同就不上傳；雲端只保留最近 10 份，較舊的自動刪除。顯示上次同步時間，失敗時以紅字顯示原因，按「重試同步」再試。「還原雲端備份」列出雲端版本，選一份下載、校驗後確認才還原（與以前相同）。
- 雲端備份檔名改為 `huchi-日期時間Z.json`。

**測試**：`flutter analyze` 無問題；`flutter test` 122 項通過（1 項需真實 Claude Code，預設略過）。新增 `test/cloud_sync_test.dart` 7 項：打開開關會上傳一次、內容沒變不重傳、紀錄變動自動上傳、關閉時不上傳、失敗顯示原因且重試成功後清除、只保留最新幾份並先刪最舊的、未登入時不上傳並說明、開關與上次同步時間重開後仍在。

**未驗證**：實際用你的 Google 帳號登入並上傳到雲端硬碟（Windows 與手機都還沒試）。

## 1.7.1 修正：手機上 ChatGPT 登入最後一步失敗（2026-11-24）

**問題**（你在手機上回報）：按 Continue with ChatGPT、在瀏覽器登入後，狐吃顯示 `Failed host lookup: 'auth.openai.com'`，登入沒有完成。

**原因**：按登入時，狐吃在前景向 `auth.openai.com` 取登入設定是成功的；失敗的是瀏覽器把授權碼交回之後的權杖交換。那時瀏覽器還在前景、狐吃在背景，許多手機會限制背景 App 上網（省電、省數據或背景數據限制），所以查不到網址。

**修正**
- 收到授權碼後，等狐吃回到前景才交換權杖（最多等 5 分鐘）。瀏覽器的完成頁改成請你按「回到 狐吃」按鈕。
- 網路暫時不通（查不到網址、連線失敗、逾時）時自動重試兩次，每次重試前也等 App 回到前景。
- 仍失敗時，顯示中文說明（連不上 OpenAI、請確認網路、檢查狐吃是否被限制背景數據或省電），不再顯示原始英文錯誤。
- 新增兩項測試：查不到網址兩次後第三次成功，且權杖交換在「回到前景」之後才發出；一直連不上時給出中文說明、不留下任何登入資料。

**檢查**：`flutter analyze` 無問題；`flutter test` 115 項通過（1 項需真實 Claude Code，預設略過）。

**未驗證**：實際在你的手機上登入。模擬器沒有 ChatGPT 帳號；請裝 1.7.1 後再試一次。

## 1.7.0 更新：改為個人所有的身分（2026-11-24）

**變更**：Android App ID 與 namespace 改為 `dev.oufei.huchi`（Kotlin 套件路徑一併移動），iOS Bundle ID 同步更改；Windows 版本資訊改為 CompanyName `Oufei`、ProductName `Huchi`、著作權 `Copyright (C) Oufei`，資料夾因此變成 `%APPDATA%\Oufei\Huchi`；返回連結改為 `huchi://auth/return`；備份格式識別改為 `huchi.backup`（舊的 `shiji-claude.backup` 仍可還原，雲端備份清單兩者都列）；App 內與發行檔名不再出現「Claude 版」。發行簽章金鑰本來就是在這台電腦產生、只屬於你，沒有更換。「Claude 訂閱」分析來源的名稱保留，因為它指的是那個服務本身。

**Windows 資料搬移**：第一次啟動時，若新資料夾沒有資料庫、舊資料夾有，就把舊資料夾複製過來（略過 Claude 的暫存工作資料夾），舊資料夾不動。新增 `test/identity_test.dart` 驗證：會複製資料庫、復原副本與加密憑證檔；不覆蓋新資料夾已有的資料；沒有舊資料時什麼都不做；舊格式的 JSON 備份仍可還原。

**檢查**：`flutter analyze` 無問題；`flutter test` 113 項通過（1 項需真實 Claude Code，預設略過）。

## 1.6.0 更新：食物分析可放多張照片（2026-11-24）

**變更**
- AI 頁的食物分析最多可放 4 張照片，全部放進同一次分析。手機「拍照」每次加一張（按鈕改名「再拍一張」），「相簿」用系統的多選；電腦一次可選多個檔案。每張照片各有標籤可個別刪除，下方橫向預覽全部照片。滿 4 張時新增按鈕會停用。
- GPT 訂閱與 Claude 訂閱兩個來源都改為一次送出多張圖片；超過一張時，提示詞會告訴 AI 這些照片是同一餐、同一份食物只算一次。
- 分析紀錄仍只存一個圖片指紋（單張照片沿用該張的 SHA-256，多張時對各張指紋再取一次 SHA-256），資料庫結構與備份格式不變。
- 體脂報告讀取維持一次一張。

**測試**：`flutter analyze` 無問題；`flutter test` 109 項通過（1 項需真實 Claude Code，預設略過）。更新的測試涵蓋：拍照後再加相簿多選、上限 4 張、刪除一張後才能再加、3 張照片在同一次請求送出；電腦版一次選多個檔案；ChatGPT 請求內含每張圖片與「共 2 張照片」提示；Claude 的請求內含每張圖片，任何一張過大都不會送出。

**模擬器實測**（Android 16，release APK）：按「相簿」開啟系統的多選相片挑選器，一次選 3 張 3000×2000 的照片，按 Done 後三張都帶回 App（各自縮小後約 17 KB），各有標籤與預覽，拍照按鈕變成「再拍一張」。送出分析這一步**未測**：模擬器沒有登入 ChatGPT。

## 1.5.0 更新：Android 手機自動備份（2026-11-24）

**變更**：開啟 Android 內建的 Google 備份與換機轉移，但規則只納入紀錄資料庫 `files/shiji.db`（與可能存在的 `shiji.db-wal`）。登入憑證所在的 shared_prefs 不在納入清單內，所以不會被備份。設定頁的「備份、還原與匯出」在 Android 上多一段說明。

**模擬器實測**（Android 16，模擬器沒有登入 Google 帳號，所以改用 Android 內建的測試用本機備份通道 LocalTransport；備份規則與流程和 Google 通道相同，只差存放位置）

| 步驟 | 結果 |
|---|---|
| 新增體重 68.4 kg、體脂 21.5 % | 首頁顯示已記錄 |
| `bmgr backupnow` | 成功，約 80 KB |
| 解除安裝 → 重新安裝 → 開啟 | 68.4 kg、21.5 % 自動回來 |

另外發現：App 被「強制停止」時，Android 會跳過它的備份（回報 Backup is not allowed）。這是 Android 本身的規則，一般使用不會發生。

**未驗證**：
- 真實 Google 帳號通道與實體手機換機：模擬器沒有登入 Google。
- 備份檔內容：還原後測試通道的檔案已被清除，沒能打開來看。憑證不在備份內，是依規則檔只列 `shiji.db`、Android 只備份列出的檔案這一點推論的。

## 1.4.0 更新：改名「狐吃」、小狐狸主題（2026-11-23）

**變更**
- App 名稱改為「狐吃」（Android 桌面名稱、Windows 視窗標題與 exe、iOS 顯示名稱、App 內標題）。App ID、資料位置、備份格式不變，可直接覆蓋 1.3.0。
- 角色圖由 Codex 依角色設定原創繪製：三種表情與 App 圖示，原圖、需求與 Codex 報告放在 `design/fox/`。
- 櫻花粉主題（淺色與深色）；首頁加上小狐狸對話泡泡，空白畫面與標題列也換成她。
- 她的台詞只吐槽「沒記錄」「熬夜」；熱量超標一律溫和，不提體重、體脂、身材。新增 `test/fox_lines_test.dart` 守住這條規則。

**驗收 Codex 的圖**：5 張都是 1024×1024；三張表情與圓角圖示的四角是真正透明，滿版圖示不透明。三張表情是同一角色、同一姿勢，和服完整、適合所有年齡，縮到 48 px 仍認得出來。Codex 的報告寫明沒有把 3D 模型截圖交給生圖工具，只擷取了顏色。小瑕疵：三張表情不是只改臉，整張圖都有細微差異（肉眼看不出來）。

**檢查**：`flutter analyze` 無問題；`flutter test` 109 項通過（1 項需真實 Claude Code，預設略過）；Windows release、debug APK、arm64-v8a／armeabi-v7a release APK 都建置成功。模擬器（Android 16）實測：桌面圖示與名稱「狐吃」、首頁標題列圖示、小狐狸與對話泡泡都正常顯示。

## 1.3.0 更新：APK 拆分、模擬器實測、大量資料效能（2026-11-23）

**變更**
- release APK 依晶片拆成 arm64-v8a（23,386,529 bytes）與 armeabi-v7a（21,041,385 bytes），取代 66,732,733 bytes 的單一 APK。所有拆分檔 versionCode 都是 4，可直接覆蓋 1.2.0（versionCode 3）。權限仍只有 `INTERNET`，簽章不變。
- AI 頁照片標籤：Android 回傳的暫存檔名（如 `scaled_<一長串>.jpg`）改顯示為「照片」，讓大小看得到。這是模擬器實測時發現的。
- 新增 `test/perf_test.dart`：大量資料的效能測試。

**Android 模擬器實測**（新建 AVD：Android 16／API 36、x86_64、Google APIs，裝的是 x86_64 release APK）

| 項目 | 結果 |
|---|---|
| 安裝並啟動 release APK | 正常 |
| AI 頁顯示「拍照」「相簿」 | 正常 |
| 按「拍照」→ 系統相機 → 確認 → 回到食記 | 照片帶回，標籤顯示大小（模擬器相機照片約 28 KB） |
| 拍照期間 Android 把食記的程序關掉（以 `am kill` 模擬記憶體不足，PID 4350 → 5408） | 回來時 App 重新啟動到首頁；打開 AI 頁後自動取回剛拍的照片 |
| 從相簿選 4000×3000、10,001,406 bytes 的照片 | 縮成 1.2 MB 後才帶入（測試圖是雜訊，是最難壓縮的情況，實際食物照片會更小） |
| 按「開始分析」送到 AI | **未測**：模擬器沒有登入 ChatGPT |

**大量資料效能**（`test/perf_test.dart`，PC 上的測試環境、記憶體資料庫；手機較慢，請把數字視為相對參考）

模擬 3 年資料：食物 6,575 筆、身體數據 1,643 筆。

| 操作 | 耗時 |
|---|---|
| 開啟 App 載入全部資料 | 26.7 ms |
| 新增一筆食物（含重新載入） | 26.5 ms |
| 首頁今日摘要 | 0.1 ms |
| 體重體脂統計（每日平均、7/14/30 天、趨勢） | 1.4 ms |
| 近 7 天營養圖表 | 0.1 ms |
| 全部日期搜尋 | 0.3 ms |
| 匯出飲食 CSV | 53.3 ms |
| 產生 JSON 備份 | 73.2 ms |

結論：三年份資料下沒有明顯慢的地方，所以這次沒有為效能改程式。列表本來就有上限（搜尋結果 200 筆、體態紀錄 120 天）。

**檢查**：`flutter analyze` 無問題；`flutter test` 全部通過（含新增的效能測試；1 項需真實 Claude Code，預設略過）；Windows release 與 APK 皆重新建置。

## 1.2.0 更新：手機拍照與自動縮圖（2026-11-23）

**變更**：手機版 AI 頁的食物分析與體脂報告讀取加上「拍照」，與「相簿」並列；照片經 `image_picker` 縮到長邊 2048 像素、JPEG 品質 85；Android 在拍照期間關掉 App 時，下次開 AI 頁會取回照片；照片標籤顯示大小。電腦版維持從檔案選取，沒有相機按鈕。iOS 加上相機與相簿的用途說明。

**環境**：重新安裝工具鏈：Flutter 3.47.6（官方壓縮檔，SHA-256 已核對）、Android 命令列工具（官方壓縮檔，SHA-1 已核對）、Platform 36、Build-Tools 36.0.0、NDK 28.2、CMake 3.22.1，安裝時依 sdkmanager 的要求接受了 Android SDK 授權條款。JDK、Gradle 與套件快取沿用原有的。

| 檢查 | 結果 |
|---|---|
| `flutter analyze` | 無問題 |
| `flutter test` | 105 項通過（新增 2 項：手機拍照並分析、取回中斷的照片、桌面版無相機按鈕；另 1 項需真實 Claude Code，預設略過） |
| Windows release | 建置成功，實際啟動正常；版本 1.2.0+3，資料目錄與先前相同 |
| debug／release APK | 建置成功；release 為 1.2.0、versionCode 3，簽章與先前相同（可覆蓋安裝），權限仍只有 `INTERNET` |
| 真機或模擬器上的拍照 | 1.2.0 當時未測；已在 1.3.0 用模擬器補測，見上一節。 |

以下第 0 節起是 1.1.0 的紀錄，內容未變。

## 0. 1.1.0 追加需求：Claude 訂閱分析來源

### 官方查核結論（2026-10-06）

| 問題 | 官方依據 | 實作 |
|---|---|---|
| 用什麼路徑才算「使用訂閱額度」 | 支援文章：Agent SDK、`claude -p`、以訂閱認證的第三方 App 的用量計入訂閱（6 月 15 日更新：變更暫停，現況不變）。Agent SDK 總覽：其他語言請以子行程執行 CLI（`claude -p`） | 食記以子行程執行使用者自己安裝的官方 Claude Code CLI |
| 能否自己做 Claude 登入 | 法律與合規頁：第三方不得在自己的程式提供 Claude.ai 登入，不得收集、保存或轉手憑證；登入須在 Anthropic 自己的流程完成 | 沒有內建登入；不讀取憑證檔；只顯示 `claude auth status`；登入／登出以終端機開啟 `claude auth login`／`logout` |
| 如何避免落到 API Key | 認證頁的優先順序：雲端供應商 → `ANTHROPIC_AUTH_TOKEN` → `ANTHROPIC_API_KEY`（`-p` 下一律使用）→ `apiKeyHelper` → 訂閱權杖 → 訂閱登入；headless 頁：`--bare` 不使用訂閱登入 | 清除子行程所有 `ANTHROPIC*`／`CLAUDE*` 環境變數（保留三個與訂閱或設定目錄有關的）；每次分析前檢查 `authMethod`；不使用 `--bare`；程式內沒有輸入 API Key 的地方 |
| Android 能不能用 | 系統需求只有 macOS、Windows、Linux；Agent SDK 只有 Python／TypeScript | Android 顯示「此平台尚未支援」與原因，分析停用，不做橋接 |

### 已實測（Windows，真實的 Claude Code 2.1.288）

這台電腦沒有獨立安裝 Claude Code，實測用的是 Claude 桌面版內附、由 Anthropic 簽署的同一個 CLI 執行檔，只透過食記的「指定路徑」機制指向它；食記的自動尋找**不會**使用那個位置。

| 項目 | 結果 |
|---|---|
| `claude --version`、`claude auth status`（乾淨環境） | 版本 `2.1.288 (Claude Code)`；狀態 JSON 為 `loggedIn:false`、`authMethod:"none"`、結束代碼 1——**這台電腦的 Claude Code 在獨立環境下沒有登入** |
| 食記使用的整串 `claude -p` 參數（含 `--safe-mode`、`--tools ""`、`--strict-mcp-config`、`--system-prompt-file`、stream-json 輸入） | 全部被接受（沒有參數錯誤）；init 事件顯示 `tools: []`、`mcp_servers: []`、`apiKeySource: "none"`、`permissionMode: "dontAsk"` |
| 含圖片的 stream-json 輸入 | 被接受並進入執行階段 |
| 未登入時的輸出 | `subtype:"success"` 但 `is_error:true`、`result:"Not logged in · Please run /login"`、結束代碼 1、`total_cost_usd:0`。食記正確判定為失敗並顯示「尚未登入」 |
| 經由食記的程式碼（`ClaudeConnection`／`ClaudeSubscriptionProvider`）驅動真實 CLI | Dart VM 測試與 **Windows 原生整合測試（在真正的 GUI 程序內）** 各跑一次：找到執行檔 → 版本 → 狀態為未登入 → 分析被拒絕、沒有發出請求 |
| 開啟終端機執行 Claude Code 指令 | 實際開啟了一個 `cmd.exe /k <claude.exe> --version` 的主控台（確認後已關閉） |
| Windows 版 UI | 來源切換、Claude 卡片的「找不到 Claude Code」狀態（原生整合測試）；其餘狀態以 Widget 測試涵蓋 |

以上所有實測都**沒有發出任何模型請求，沒有消耗訂閱額度**。

### 以模擬的 CLI 測試（自動化）

`claude_test.dart` 20 項與 Widget 測試 4 項，以一個照腳本回應的假執行檔取代 CLI（其中「未登入」的狀態與輸出是從真實 CLI 擷取的原文）：

- 環境清理：`ANTHROPIC_API_KEY`、`ANTHROPIC_AUTH_TOKEN`、`ANTHROPIC_BASE_URL`、`CLAUDE_CODE_USE_BEDROCK`、`CLAUDE_CODE_SIMPLE` 等一律移除（不分大小寫），只保留 `CLAUDE_CONFIG_DIR`、`CLAUDE_CODE_OAUTH_TOKEN`、`CLAUDE_CODE_GIT_BASH_PATH`。
- 尋找執行檔的順序；自訂路徑錯誤時不會悄悄改用別的。
- `authMethod` 為 `claude.ai`／`oauth_token` 才放行；`api_key`、`api_key_helper`、`third_party` 一律拒絕，而且**完全不執行 `claude -p`**。
- 參數不含 `--bare` 與 `--dangerously-skip-permissions`；提示經由檔案傳遞；圖片以 base64 區塊送入標準輸入；模型名稱含空白或旗標會被擋下；圖片過大會被擋下。
- 輸出解析：成功、`is_error`、沒有結果、`error_max_turns`、額度訊息、空白回覆、輸出顯示用了 API Key 時捨棄結果、逾時。
- UI：切到 Claude 後分析只呼叫 Claude、草稿標示來源、確認後才寫入、備註為「AI 估算（Claude 訂閱）」、分析紀錄的 provider 為 `claude-subscription`、model 為 CLI 回報的模型；切回 GPT 後 GPT 的登入與模型都還在，之後只呼叫 GPT。
- Claude 失敗（未登入、回覆無法解析、臨時變成 API Key 登入）時顯示含來源名稱的錯誤，**GPT 的呼叫次數始終為 0**，沒有草稿、沒有紀錄，來源選擇不變。
- 不支援的平台：顯示原因、分析按鈕停用、沒有啟動任何程序，可一鍵改回 GPT。
- 相容性：1.0.0 的備份（沒有來源設定）可還原，來源預設為 GPT；來源與 Claude 模型隨 1.1.0 的備份移轉；分析紀錄的來源與模型保留在備份中。

### 需要本人登入後驗收

1. 安裝官方 Claude Code（`winget install Anthropic.ClaudeCode` 或 `irm https://claude.ai/install.ps1 | iex`），執行 `claude auth login` 以 **Claude 訂閱帳號**登入。
2. 食記 → AI → 來源選「Claude 訂閱」→ 重新檢查。請確認顯示「可以使用」與你的帳號。這一步同時驗證**已登入時 `claude auth status` 的實際欄位**（email、方案名稱等欄位名稱是我依文件推定的，只有 `authMethod` 的取值是文件明載）。
3. 文字分析一次、食物照片分析一次、體脂報告讀取一次、趨勢摘要一次；確認草稿可修改、確認後才寫入、紀錄顯示來源與模型。
4. （選做）確認額度用盡或選了帳號不能用的模型時，錯誤訊息清楚。

**未驗證**的部分就是上面這些：真實的訂閱推論（文字與圖片）、模型回覆實際是否符合 JSON 格式、已登入的狀態欄位、額度與模型錯誤的實際訊息、`apiKeySource` 在訂閱登入時的實際取值。

### 平台限制

- **Android**：不支援，已在模擬器的正式 APK 上確認畫面（`screenshots\android-claude-unsupported.png`）：來源列顯示「此平台尚未支援」，選取後顯示兩點原因與「改用 GPT 訂閱」。Android 原生整合測試也斷言了這個狀態。GPT 訂閱在 Android 上不受影響。
- **沒有做手機→電腦的橋接**：不是官方支援的路徑，且會使電腦上的程式成為代轉訂閱請求的網路服務，與條款中「不得代其使用者經由訂閱憑證轉送請求」的精神相近。若你仍希望自用，需要另外評估與實作。
- **僅限自用**：未經 Anthropic 核准的第三方產品不得向其使用者提供 Claude.ai 登入或訂閱額度。把這個程式發給別人使用時，Claude 這部分不適用。
- 官方預告 `--bare` 將成為 `-p` 的預設；屆時這條路徑可能需要調整。

## 1. 環境

| 項目 | 版本 |
|---|---|
| 作業系統 | Windows 11 家用版 10.0.26200（x64） |
| Flutter／Dart | 3.47.6 stable／3.13.5 |
| Windows 工具鏈 | Visual Studio 2026 Insiders，MSVC v14.51（含 ATL） |
| Android | SDK Platform 36、Build-Tools 36.0.0、NDK 28.2、JDK Temurin 21.0.12 |
| Android 測試裝置 | Android 15（API 35）x86_64 模擬器，1080×2400，以唯讀模式啟動 |
| 開發人員模式 | 未開啟（以 `tool/link_plugins.ps1` 的目錄連接代替符號連結） |

工具鏈重用既有的 Flutter、Android SDK、JDK、Gradle 與 pub 快取。原版專案目錄（`outputs\nutrilog`）只讀取了 README、GOOGLE_DRIVE_SETUP 與 BUILD_REPORT 三份說明文件，沒有修改，也沒有複製其原始碼。模擬器使用既有的 AVD，但以 `-read-only` 啟動，結束後不會留下任何變更。

## 2. 結果總覽

| 檢查 | 結果 | 說明 |
|---|---|---|
| `flutter analyze` | **通過**，No issues found | lib、test、integration_test 全部 |
| `flutter test` | **通過**，103 項（另有 1 項需指定真實 CLI 才執行的測試，預設略過；指定後亦通過） | 單元與 Widget 測試，見第 0、3 節 |
| `flutter build windows --release` | **成功** | `build\windows\x64\runner\Release\`，約 34 MB |
| `flutter build apk --debug` | **成功** | 173,124,769 bytes |
| `flutter build apk --release` | **成功** | 66,550,732 bytes，含 arm64-v8a／armeabi-v7a／x86_64 |
| Windows 原生整合測試 | **通過**，5／5 | 真實 SQLite、資料目錄、認證管理員；含真實 Claude Code CLI（未登入） |
| Android 原生整合測試 | **通過**，4 項（真實 CLI 那一項在 Android 不適用，略過） | 模擬器上的真實 sqflite、Keystore；含 Claude「尚未支援」畫面 |
| Windows release 實際啟動 | **通過** | 見第 5 節 |
| Android release APK 安裝、啟動、輸入、升級 | **通過** | 見第 6 節 |
| 真實 Claude 訂閱推論 | **未驗證** | 這台電腦的 Claude Code 未登入，需本人登入，見第 0 節 |
| 真實 ChatGPT 帳號登入與推論 | **未驗證** | 需本人登入，見第 7、9 節 |
| 真實 Google 帳號登入與 Drive 傳輸 | **未驗證** | 需先建立 Google Cloud 專案，見第 9 節 |

以上數字來自最後一次完整執行（`tool\build.ps1` 的 checks → windows → android），之後沒有再修改 `lib\`、`test\` 或原生專案的任何檔案；其後只更新了本報告的文字並重新打包。

## 3. 單元與 Widget 測試（103 項）

| 檔案 | 數量 | 涵蓋內容 |
|---|---|---|
| `calculations_test.dart` | 17 | IANA 時區換日、04:00 結算、結算前後往返一致、日光節約日 23／25 小時、跨月跨年；同日多筆體重先平均；缺測日不補零不沿用；7／14／30 日視窗邊界；週比較；以實際天數差做線性趨勢；滾動平均；BMI、脂肪量、分級；每日／分餐合計、完成率、剩餘與超出；份量比例換算且往返無偏移；7 日營養視窗區分「沒紀錄」與「0 大卡」 |
| `goals_validation_test.dart` | 11 | 目標雙向連動（改克數→熱量、改熱量→三項等比）；反覆修改 1500 次不漂移；示範若讀回兩位小數會漂移（100→100.01）而本實作不會；舊資料熱量與克數不一致時的比例；全零時的預設比例；設定以完整精度往返；無效設定被拒絕；全形數字與千分位解析；各欄位範圍檢查；數字格式化 |
| `store_backup_test.dart` | 14 | schema 為 UUID 文字主鍵且無 AUTOINCREMENT、每表都有同步欄位；飲食與體態的新增／修改／軟刪除（保留墓碑、版本遞增）；食品庫自動學習與依使用次數、最近使用排序；設定完整精度與結算時間改變歸日；複製前一天／上一餐、批次寫入失敗整批回滾；關閉重開資料庫檔；JSON 六表往返（UUID 不變、含墓碑、不含憑證）；八種損壞／不合法備份在寫入前被拒絕；復原副本寫不進去時取消還原；還原失敗整筆回滾；磁碟復原副本保留份數；CSV 的 BOM、CRLF、引號、公式防護、紀錄日欄位 |
| `auth_ai_test.dart` | 16 | PKCE S256（RFC 7636 附錄 B 向量）；ID token 的簽章、issuer、audience、期限、nonce、未知金鑰、`alg=none`；ChatGPT 登入完整流程（見第 7 節）；SSE 解析（分段、註解、多行）；模型清單過濾；Responses 請求格式；未收到 `response.completed` 視為失敗；額度／失敗／不完整錯誤；AI 回覆解析與不合理數值拒絕 |
| `cloud_test.dart` | 12 | Drive 上傳 metadata、UTF-8 位元組長度、上傳後校驗；校驗不符視為不可信；拒絕非 Google 的上傳位址；清單分頁與排序；重複分頁權杖不會無限迴圈；下載的大小與 SHA-256 校驗；401 只更新權杖一次且不洩漏原始回應；超過 50 MB 本機拒絕；Google 桌面 OAuth 的 loopback、PKCE、state、scope 檢查、權杖更新共用、`invalid_grant` 登出；Desktop JSON 匯入驗證 |
| `claude_test.dart` | 20（＋1 項選擇性） | Claude 訂閱來源，內容見第 0 節 |
| `app_widget_test.dart` | 13 | 手機寬度：底部導覽、首頁七項重點數字、三個固定操作；桌面寬度：側邊欄；360×720 下六個分頁皆無版面溢出並可切換深色；**以手機與桌面兩種尺寸各跑一次的「有資料」情境**（25 天體重含同日多筆與缺測、5 天飲食含一天超標）：首頁平均與週比較、體態清單與當日平均、體重／體脂折線圖與 30／90 天／1 年切換、7 日熱量柱狀圖與「無紀錄」標示、複製前一天（預覽 3 筆 1740 kcal）、搜尋與「搜尋所有日期」、餐別篩選、由紀錄選單刪除、食品庫累計使用次數；從手機介面新增體重與飲食、空白體態被擋下、選食品庫項目改份量後按比例換算並寫入；目標欄位雙向連動與完整精度儲存後首頁同步；AI 結果在確認前不寫入、捨棄不寫入、確認後才寫入；設定頁 JSON 匯出→損壞檔被拒→取消不還原→確認後還原並先存復原副本 |

Widget 測試使用真實的 SQLite（記憶體資料庫）與真實的 Repository／AppState，只有 AI、雲端與檔案選擇器是替身。1.1.0 新增的 4 項 Widget 測試（來源切換、Claude 失敗不改用 GPT、不支援平台、設定頁切換）與目標／備份的相容性測試見第 0 節。

## 4. 原生整合測試（`integration_test/native_flow_test.dart`）

同一份測試在兩個平台各跑一次，Windows 5／5、Android 4 項通過（第 5 項是真實 Claude Code CLI，只在 Windows 指定路徑時執行）：

1. **資料目錄屬於本版**：Windows 回傳路徑結尾為 `ClaudeBuild\Shiji`；Android 路徑含 `app.claudebuild.shiji`；兩者都不含原版的識別字。
2. **安全儲存往返**：以平台真正的機制（Windows 認證管理員＋加密檔／Android Keystore）寫入含中文的機密、覆寫、讀回、刪除。使用獨立的測試鍵名，測試後已清除。
3. **原生 SQLite 資料流程**：新增三筆體重（同日兩筆）→ 當日平均與 7 日平均；04:00 結算下凌晨 02:00 的紀錄歸前一天；複製前一天到今天並改餐別；修改份量與營養；軟刪除；匯出 JSON 到磁碟、產生 CSV；在第二個資料庫（代表另一台裝置）還原並比對兩邊所有資料列完全相同；用磁碟上的復原副本還原回原狀；關閉後重新開啟資料庫檔資料仍在。
4. **在原生視窗啟動 App 並透過 UI 新增體重**；AI 頁在未登入時顯示登入按鈕且沒有寫入任何資料；切到 Claude 來源後，Windows 顯示「找不到 Claude Code」（測試刻意不指向任何執行檔），Android 顯示「這個平台尚未支援」。
5. **真實 Claude Code CLI**（僅 Windows、需指定路徑）：從 GUI 程序內啟動 CLI，取得版本與登入狀態，並確認未登入時分析被拒絕。

這些測試使用自己的暫存資料庫檔與暫存目錄，結束後刪除；AI 與雲端使用「禁止連網」的替身。

## 5. Windows release 實測

- 直接執行 `build\windows\x64\runner\Release\shiji.exe`：視窗標題為「食記」（U+98DF U+8A18）、程序持續回應。
- 資料寫在 `%APPDATA%\ClaudeBuild\Shiji\`（`shiji.db` 與安全儲存檔）。因為這次實測，該目錄現在已存在一份只有預設設定的空白資料庫。
- 截圖 `screenshots\windows-home.png`（1500×1000，側邊欄版面）與 `screenshots\windows-narrow.png`（560×1000，自動切換為底部導覽與固定操作列）。截圖以視窗自繪方式取得，不含桌面上其他內容。
- 打包後另外把 ZIP 解壓到別的資料夾，從那裡啟動 `食記.exe` 驗證（見第 8 節）。

## 6. Android release APK 實測（模擬器）

| 項目 | 結果 |
|---|---|
| `apksigner verify` | Verifies；APK Signature Scheme v2；RSA 3072 |
| 套件資訊（aapt2） | `app.claudebuild.shiji`、versionName 1.1.0、versionCode 2、minSdk 24、targetSdk 36、顯示名稱「食記」；簽章與 1.0.0 相同 |
| 權限 | 只有 `INTERNET`（另有 AndroidX 自動產生、僅供 App 內部使用的 `…DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`）。安全儲存套件帶入的生物辨識權限用不到，已在 manifest 移除 |
| 安裝與冷啟動 | `adb install` Success；`am start -W` Status ok、LaunchState COLD、約 1.4 秒 |
| 與原版並存 | 模擬器上原版 `dev.nutrilog.nutrilog` 1.2.1 與本版同時存在；原版的 lastUpdateTime 沒有變動 |
| 從 1.0.0 升級並保留資料 | 先安裝先前交付的 1.0.0 release APK，從畫面輸入體重 68.2 → 以 `adb install -r` 安裝 1.1.0：versionCode 1→2、firstInstallTime 不變、首頁仍顯示 68.2 kg（`screenshots\android-home.png`） |
| Claude 來源畫面 | 來源列「Claude 訂閱：此平台尚未支援」；選取後顯示原因與「改用 GPT 訂閱」（`screenshots\android-claude-unsupported.png`） |
| 返回連結 | 1.0.0 時驗證過：`shijiclaude://auth/return` 解析到本 App 的 MainActivity，回到前景後仍停在原分頁。1.1.0 沒有更動這部分，未重測 |

1.1.0 的 release APK 另外做了全新安裝與冷啟動（Status ok、LaunchState COLD）。`screenshots\android-food.png` 是 1.0.0 時的畫面，該頁在 1.1.0 沒有變更。

Release 憑證指紋（公開資訊，不是私鑰）：

```text
SHA-1    83:21:6B:54:4F:C1:0B:AD:29:EC:5B:DE:57:D3:CE:05:B7:F1:8D:98
SHA-256  4B:D2:4C:6F:65:29:6C:5B:4E:C6:29:EE:71:15:6D:65:2B:43:B5:70:3A:0E:6A:5D:8A:38:44:75:10:4A:EE:60
```

Debug APK 以這台電腦既有工具鏈的 Android debug 金鑰簽署（SHA-1 `B3:D9:54:B3:EF:D0:8F:FC:17:FC:68:7C:5A:D5:05:1A:E2:59:7D:5A`）。

**沒有做的事**：沒有在實體手機上測試；沒有測試各廠牌的檔案選擇器、背景限制與省電機制。

## 7. ChatGPT 登入：做了什麼、沒做什麼

### 對照官方文件

實作前後各讀了一次 OpenAI「Sign in with ChatGPT」開放原始碼流程的五個頁面與 `https://auth.openai.com/.well-known/openid-configuration`，並把登入頁與帳號頁的規範性要求逐條列出來核對。第二次核對時修正了四處原本不符的地方：

- `ext_agent_host_id` 改為 `urn:uuid:` 格式（見下方實測）。
- `agent_name_hint` 只在首次動態註冊時送出，重新授權時省略。
- 登出後不再保留 ID token，因此登出後的下一次登入不送 `id_token_hint`；只有工作階段失效但未登出時才送。
- 每個帳號各自保存一筆註冊（核發的 client id＋已驗證身分），可選擇既有帳號或新增帳號；登入結果若屬於另一個帳號或另一個 client id 會被拒絕，不會覆寫既有註冊。換帳號登入後重新讀取模型清單。

### 以模擬的 OpenAI 端點測試（自動化，16 項中的 9 項）

測試中的「瀏覽器」是對 App 的 loopback 位址發出真正的 HTTP 請求，與實際瀏覽器的行為相同。已驗證：授權請求的每個參數、redirect 為 `http://127.0.0.1:<埠>/auth/callback`、以核發的 client id 換權杖且不帶 secret、PKCE verifier 與 challenge 對應；state 不符、使用者拒絕、ID token 簽章被竄改、未授予 `chatgpt.tokens.use.direct`、回呼缺少核發的 client id 時一律不建立登入（前兩者連換權杖都不會發生）；重新授權、多帳號分離、權杖更新只發一次並輪替 refresh token、`invalid_grant` 清除登入、登出時撤銷、取消等待中的登入。

### 對真實 OpenAI 端點的唯讀探測（沒有登入、沒有輸入任何帳號資料）

| 探測 | 結果 |
|---|---|
| 讀取 discovery 文件 | HTTP 200；issuer、授權、權杖、撤銷、JWKS 端點與程式假設一致 |
| 讀取 JWKS | 4 把金鑰，皆為 RSA 2048、RS256、`use=sig`，符合驗證程式的要求 |
| 以瀏覽器開啟授權網址，`ext_agent_host_id` 用任意字串 | 回應 `invalid_authorize_request`，`param: ext_agent_host_id` |
| 同一網址，`ext_agent_host_id` 改為 `urn:uuid:<UUID>` | 被接受，轉到 OpenAI 的登入頁。到此為止，沒有繼續 |
| 以 curl 直接請求授權端點 | HTTP 403（對非瀏覽器用戶端的防護），無法據此判斷任何事 |

這個探測只能說明「授權請求在登入前的檢查會通過」。它**不能**說明後續步驟可用：把 redirect 路徑故意改成文件明說不合法的 `/callback` 時，同樣會先到登入頁，可見登入前並不檢查所有參數。

### 未驗證

登入之後的所有步驟——同意畫面、回呼回到 App、以真實授權碼換權杖、真實 ID token 的驗證、權杖更新與撤銷、帳號的模型清單、文字與圖片推論、額度錯誤的實際格式——都**沒有**用真實帳號跑過。開發過程沒有登入任何 ChatGPT 帳號，也沒有消耗任何訂閱額度。此外該功能在 OpenAI 端是預覽狀態，是否對你的方案開放、可用哪些模型，只有你登入後才知道。

模型清單的回應格式依文件是 `{"models":[{slug, display_name, visibility}]}`；程式另外容許傳統的 `{"data":[{id}]}` 格式，但兩者都只在模擬端點上測過。

## 8. 交付檔

`tool\build.ps1 -Target package` 產生於 `..\dist\`：

| 檔案 | 內容 |
|---|---|
| `食記-Claude版-Windows.zip` | 整個 Release 資料夾（`食記.exe`、DLL、`data\`）＋ README 與 Google 設定說明 |
| `食記-Claude版-release.apk` | 已簽署的 release APK（1.1.0，versionCode 2），可直接覆蓋安裝在 1.0.0 之上 |
| `食記-Claude版-debug.apk` | debug APK |
| `食記-Claude版-原始碼.zip` | 可重建的完整原始碼（Windows／Android／iOS target、測試、腳本、說明、`pubspec.lock`） |
| `README.md`、`GOOGLE_DRIVE_SETUP.md`、`TEST_REPORT.md` | 說明文件 |
| `SHA256SUMS.txt` | 上列各檔的 SHA-256（UTF-8） |

打包後的檢查結果記錄在本檔最後的「打包驗證」一節。

原始碼 ZIP **不包含**：`build\`、`.dart_tool\`、Gradle 與 CMake 快取、`android\local.properties`（機器路徑）、`android\key.properties` 與 `android\local-release.jks`（簽署密碼與私鑰）。私鑰與密碼只留在開發者的電腦上。

## 9. 需要本人完成的驗收

0. **Claude 訂閱（Windows）**：見第 0 節「需要本人登入後驗收」。
1. **ChatGPT**：在 AI 頁按 Continue with ChatGPT → 於瀏覽器登入並同意 → 回到 App 按「讀取模型」→ 用一段文字與一張食物照片各分析一次 → 確認草稿可修改、按確認後才出現在飲食頁。Windows 與 Android 各做一次。若任何一步出現錯誤訊息，請保留訊息文字。
2. **Google Drive**：依 [GOOGLE_DRIVE_SETUP.md](GOOGLE_DRIVE_SETUP.md) 建立專案與用戶端 → Windows 登入並上傳 → Android 登入同一帳號、重新整理、下載、還原 → 反方向再做一次。
3. **實體 Android 手機**：安裝 release APK；從相簿選圖；匯出與匯入 JSON；登入時 App 退到背景再回來。
4. **另一台 Windows 電腦**：解壓 ZIP 直接執行（確認不需安裝 Flutter；視情況需要 VC++ 可轉散發套件）。

## 10. 過程中發現並修正的問題

| 問題 | 處理 |
|---|---|
| 專案在 E:、pub 快取在 C:，Kotlin 增量編譯無法跨磁碟計算相對路徑，Android 建置失敗 | `android/gradle.properties` 設 `kotlin.incremental=false` |
| 未開啟開發人員模式，`flutter pub get` 無法建立外掛符號連結 | `tool/link_plugins.ps1` 改建目錄連接（不需管理員） |
| 內建時區資料庫沒有名為 `UTC` 的地區，備份驗證與預設時區出錯（單元測試發現） | `DayClock` 明確支援 `UTC` |
| Windows release 內的圖示字型是舊的子集，圖示全部空白（看截圖發現）；之後新增圖示時再次重現 | 確認是 Flutter 圖示子集的快取只看資產輸入；`tool/build.ps1` 在建置前清除快取的資產包 |
| 跑過 debug／整合測試後以 `--no-pub` 建置 release APK，因殘留測試外掛的註冊而編譯失敗 | 建置命令不再使用 `--no-pub`，README 已註明 |
| 手機上「AI 分析」按鈕文字折成兩行（看模擬器截圖發現） | 固定操作列改用較小內距並強制單行 |
| 真實授權端點拒絕非 `urn:uuid:` 的 host id（唯讀探測發現） | 改為 `urn:uuid:<UUID v4>`，舊格式自動重新產生 |
| 第二次對照文件發現的三處登入細節（見第 7 節） | 已修正並補測試 |
| （1.1.0）假設桌面版的登入可供 CLI 使用——實測乾淨環境下 `claude auth status` 回報未登入 | 不沿用桌面工作階段的任何環境變數；如實列為需本人登入 |
| （1.1.0）未登入時 CLI 回報 `subtype:"success"`，只看 subtype 會把錯誤訊息當成分析結果 | 以 `is_error` 與結束狀態為準；用真實輸出做測試資料 |
| （1.1.0）Claude 狀態檢查中的轉圈動畫在測試中停不下來 | CLI 包裝內的兩個本機小檔案操作改為同步，狀態檢查不再依賴真實時間 |
| APK 多出兩個用不到的生物辨識權限 | 以 `tools:node="remove"` 移除，並重跑 Android 安全儲存測試確認不受影響 |
| 手機上飲食頁的「搜尋所有日期」被擠到畫面外（補寫有資料的 Widget 測試時發現） | 篩選列改為自動換行，並以最終 APK 截圖確認 |
| 打包的 ZIP 內路徑使用反斜線（檢查 ZIP 內容時發現） | 改為自行寫入正斜線的壓縮函式 |
| 從原始碼 ZIP 全新解壓後，`tool\build.ps1` 無法完成（第一次重建檢查時發現）：沒有開發人員模式時 `flutter pub get` 有時不報錯也不建立外掛連結 | 腳本改為每次都補齊外掛連結；README 的手動步驟同步修正 |

## 11. 打包驗證（1.1.0）

| 檢查 | 結果 |
|---|---|
| Windows ZIP 解壓到另一個資料夾後執行 `食記.exe` | 啟動成功、標題「食記」、程序回應正常；版本資訊 CompanyName＝ClaudeBuild、ProductName＝Shiji、FileVersion＝1.1.0+2（資料目錄因此與 1.0.0 相同，既有資料沿用） |
| `dist` 內的 release APK | 與建置輸出逐位元相同；該檔已在模擬器完成「1.0.0 → 1.1.0 覆蓋升級」與「全新安裝、冷啟動」 |
| `dist` 內的 debug APK | 與建置輸出逐位元相同。1.1.0 的 debug APK 沒有另外安裝測試（1.0.0 時測過安裝與啟動；debug 與 release 簽章不同、互相覆蓋會被拒絕，當時也實測過） |
| 原始碼 ZIP 內容 | 含 `lib\`、`test\`、`integration_test\`、`android\`、`windows\`、`ios\`、`tool\`、`pubspec.yaml`、`pubspec.lock` 與三份說明；不含 `key.properties`、`*.jks`、`local.properties`、`build\`、`.dart_tool\`；路徑一律為正斜線 |
| `SHA256SUMS.txt` | 逐一重新計算，全部相符 |

**從原始碼 ZIP 重建**：把 1.1.0 的原始碼 ZIP 解壓到全新的資料夾（沒有任何建置輸出或外掛連結），只用 ZIP 內的檔案執行：

| 步驟 | 結果 |
|---|---|
| `tool\build.ps1 -Target checks` | 自動補齊外掛連結；`flutter analyze` No issues found；`flutter test` 103 項通過（1 項選擇性測試略過） |
| `tool\build.ps1 -Target windows` | 建置成功；重建出的 exe 啟動正常、標題「食記」；圖示字型子集 8,856 bytes，與交付版相同 |
| `flutter build apk --release` | 建置成功。ZIP 內沒有簽署金鑰，所以如設計退回以 debug 金鑰簽署，僅供自行測試 |

重建檢查沒有包含 debug APK 與原生整合測試；這兩項只在開發用的工作目錄執行過。

時間順序說明：本節的文字是在上述重建檢查完成後才寫進報告，寫完後再執行了最後一次打包。因此最終的原始碼 ZIP 與受測的那一份只差在這份報告的內容；二進位檔（Windows ZIP、兩個 APK）沒有重新建置。最後一次打包後又核對了檔案清單、ZIP 路徑格式與 `SHA256SUMS.txt`，並把最終的 Windows ZIP 解壓執行了一次。用來重建的暫存資料夾已刪除。

## 12. 尚未實作

Claude 訂閱分析在 Android／iOS（官方不支援，見第 0 節）。相機直接拍照、條碼掃描、通知與提醒、Health Connect（步數／睡眠／運動）、桌面小工具、裝置間自動同步：只有介面預留。iOS 未在 macOS／Xcode 建置。Windows 沒有安裝精靈與程式碼簽章。
