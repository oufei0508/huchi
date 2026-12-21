<p align="center">
  <img src="docs/screenshots/icon.png" width="128" alt="狐吃 圖示">
</p>

<h1 align="center">狐吃 Huchi</h1>

<p align="center">
  和狐狸神使「小狐狸」一起記錄飲食與體態的 App<br>
  離線優先 · 用你自己的 ChatGPT／Claude 訂閱做 AI 分析 · Google 雲端硬碟自動備份
</p>

<p align="center">
  <img alt="Android" src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white">
  <img alt="Windows" src="https://img.shields.io/badge/Windows-10%2F11-0078D4?logo=windows&logoColor=white">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.47-02569B?logo=flutter&logoColor=white">
  <img alt="Version" src="https://img.shields.io/badge/version-1.16.0-D14D7E">
  <img alt="Tests" src="https://img.shields.io/badge/tests-185%20passed-brightgreen">
</p>

---

## 截圖

| 首頁 | 飲食 | 體態 |
|:---:|:---:|:---:|
| <img src="docs/screenshots/home.png" width="240"> | <img src="docs/screenshots/food.png" width="240"> | <img src="docs/screenshots/body.png" width="240"> |
| **常吃組合** | **聊天記到今天** | **AI** |
| <img src="docs/screenshots/combo.png" width="240"> | <img src="docs/screenshots/record.png" width="240"> | <img src="docs/screenshots/ai.png" width="240"> |

<sub>截圖為 Android 模擬器上的示範資料（`tool/make_demo_db.dart` 產生），AI 回覆為預設文字。</sub>

## 功能

### 記錄（全部離線可用）
- **飲食**：早餐／午餐／晚餐／點心，份量與熱量、蛋白質、脂肪、碳水（選填纖維、糖、鈉）；改份量時營養依比例換算。
- **快速輸入**：常用與最近食物一鍵帶入、食品庫自動累積、複製前一天／上一餐／單筆、補登任一天。
- **常吃組合**：把記過的一餐（例如蛋餅＋豆漿）存成組合，之後在「新增飲食」上方點一下整組加入。
- **掃條碼**：手機用相機掃包裝條碼（電腦可手動輸入），從 [Open Food Facts](https://world.openfoodfacts.org) 帶入營養；查不到時手動輸入一次，下次掃描就直接從食品庫帶入。只送出條碼號碼。
- **定時提醒**（Android）：早餐、午餐、晚餐、量體重，各自開關與時間；通知用你設定的 AI 人設口吻。
- **體態**：體重、體脂率；自動算 BMI 與脂肪量，同一天多筆先取平均。
- **運動**：有氧（時間、距離、消耗）與重訓（組數 × 次數 × 重量）；可依體重粗估消耗。消耗只做紀錄，不會自動加進熱量目標。
- **訓練菜單**：自己排或讓 AI 排，一鍵照菜單記錄今天做完的動作（可勾選、改成實際組數重量）。
- **搜尋與篩選**：依食物名稱、備註、餐別，可跨所有日期。

### 統計與目標
- 首頁今日熱量與三大營養素完成率、剩餘／超出量、分餐合計，小狐狸會依情況說一句話。
- 每日營養目標**雙向連動**（4／9／4 kcal/g），全精度儲存、畫面顯示兩位小數。
- 自訂**換日時間**與 IANA 時區（凌晨宵夜可算前一天），日光節約時間不出錯。
- 趨勢（在「體態」分頁）：體重 7／14／30 日平均、週比較、線性趨勢、體重與體脂折線圖。
- **每週平均**（首頁「今日攝取」下方、飲食頁「更多」、趨勢頁）：週一到週日的平均熱量與三大營養素，和目標、前一週比較，可往前翻；同頁有當週平均體重與運動。沒紀錄的日子不算，今天還沒結束也先不算（可勾選「含今天」）。
- **「我的」**：目標體重與日期、身高、年齡、性別、活動量；BMI（國民健康署分級）、基礎代謝（Mifflin–St Jeor）、每日消耗，以及達成目標的建議每日攝取，速度太快會提醒。

### AI（使用你既有的訂閱，不需要另外付費的 API Key）
- **兩個來源**，可隨時切換，各自登入、互不影響，失敗時不會自動改用另一個：
  - **GPT 訂閱**：以 ChatGPT 帳號在系統瀏覽器登入（OAuth + PKCE），Android 與 Windows 皆可。
  - **Claude 訂閱**：使用這台電腦已登入的官方 Claude Code，**僅 Windows**。
- **食物分析**：照片（同一餐最多 4 張）或文字 → 每項食物的份量與營養。結果先成為草稿，修改並確認後才寫入。
- **體脂報告讀取**：只讀報告上印出的數字，核對後才儲存。
- **拍照記運動**：拍跑步機、飛輪等的結算畫面讀出時間、距離、消耗；拍重訓器材認出名稱，組數重量自己補。核對後才儲存。
- **AI 排菜單**：寫下或拍下你有的器材，選目標、時間、程度，AI 排一份單次菜單，修改後再存。器材描述會記住。
- **問小狐狸**：買鹹水雞、滷味、便當前即時問熱量與怎麼點，她看得到你今天、昨天吃的每一項、還剩多少額度、每日與每週平均、今天的運動；可附照片。回答下方按**「記到今天」**，AI 會把那則回答整理成清單，核對份量與餐別後直接寫入。聊天**依日期存檔、只存文字**。
- 手機可直接拍照，照片送出前自動縮到長邊 2048 px。
- **AI 人設**：每位使用者可以自己設定助手——名字、怎麼稱呼你、自稱、個性（嘴硬小惡魔／溫柔鼓勵／專業營養師／簡潔直接／自訂描述）、吐槽程度、回答長度、頭像（小狐狸／自己的圖片／不顯示），以及飲食偏好與限制（素食、不吃牛、控糖、過敏備註…），聊天推薦會避開不符合的食物。「不評論身材體重」「不做醫療診斷」兩條規則固定，優先於自訂個性。

### 資料與備份
- **Google 雲端硬碟自動同步**：資料變動後自動上傳到 App 專用資料夾，保留最近 10 份，失敗會顯示原因並可重試；還原前先校驗大小與 SHA-256。
- **Android 系統備份**：只備份紀錄資料庫，換機自動回來；登入憑證不備份。
- JSON 完整備份／還原（先驗證、先存本機復原副本、單一交易整份取代）、CSV 匯出（Excel 可直接開）。
- 登入憑證只放在系統安全儲存（Android Keystore／Windows），不進資料庫也不進備份。

### 介面
- 小狐狸主題：櫻花粉配色、淺色／深色、三種表情；她只吐槽「忘了記錄」「熬夜」，**從不評論身材**（有測試守著）。
- 有新版時首頁會提醒，點一下前往下載頁（可略過該版，也可以關閉檢查）。
- 手機用底部導覽、寬螢幕用側邊導覽；App 內使用說明；所有輸入都有檢查。

## 下載與安裝

到 [Releases](../../releases) 下載最新版本：

| 檔案 | 適用 |
|---|---|
| `huchi-<版本>-android-arm64-v8a.apk` | 近年幾乎所有 Android 手機，**不確定就裝這個** |
| `huchi-<版本>-android-armeabi-v7a.apk` | 較舊的 32 位元 Android 手機 |
| `huchi-<版本>-windows-x64.zip` | Windows 10／11，**整個資料夾**解壓縮後執行 `狐吃.exe` |

Android：把 APK 傳到手機點開安裝（需允許「安裝未知應用程式」）。新版直接覆蓋安裝，紀錄會保留。每個 Release 都附 `SHA256SUMS.txt` 可核對檔案。

## 從原始碼建置

需求：Flutter 3.47（Dart 3.13）、JDK 21、Android SDK 36；Windows 版另需 Visual Studio（「使用 C++ 的桌面開發」）。

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi   # Android
flutter build windows --release               # Windows
```

或使用一鍵腳本（檢查、測試、兩個平台建置、打包到 `..\dist`）：

```powershell
powershell -File tool\build.ps1 -Target all
```

- **Release 簽章**：在 `android/key.properties` 指向你自己的金鑰（範例與步驟見 [開發手冊](docs/DEVELOPMENT.md)）；沒有時會用 debug 金鑰簽署。
- **Google 雲端硬碟**：把自己的 OAuth 用戶端放在 `tool/google_oauth.local.json`，建置腳本會用 `--dart-define-from-file` 帶入；沒有這個檔時，使用者可在 App 內自行填入。完整步驟見 [Google 雲端設定](docs/GOOGLE_DRIVE_SETUP.md)。
- **圖示**：改了 `design/fox/icon_*.png` 後執行 `python tool/make_icons.py`。

## 專案結構

```
lib/
├── app/                 App 進入點、狀態（AppState）、主題、導覽外殼
├── core/
│   ├── database/        SQLite schema 與升級（目前第 4 版）
│   ├── models/          資料模型與欄位驗證（每列資料都經 RowReader 檢查）
│   ├── repositories/    Repository 介面與 SQLite 實作
│   └── services/        計算（營養、趨勢、能量）、換日、備份、CSV、檔案存取
├── features/
│   ├── ai/              AI 頁、聊天室、GPT／Claude 兩個來源
│   ├── auth/            Sign in with ChatGPT（OAuth、PKCE、JWT 驗證）
│   ├── cloud/           Google 登入、雲端硬碟備份、自動同步
│   ├── dashboard/       首頁與小狐狸台詞
│   ├── food_tracking/   飲食記錄、食品庫
│   ├── body_metrics/    體態記錄
│   ├── workout/         運動紀錄、訓練菜單、拍照讀取與 AI 排菜單
│   ├── analytics/       趨勢圖表
│   ├── me/              「我的」頁
│   └── settings/        設定
└── widgets/             共用元件、小狐狸
test/                    單元與畫面測試（185 項）
integration_test/        Windows 原生流程測試
design/fox/              小狐狸原圖、作圖需求與製作報告
tool/                    建置、圖示、示範資料腳本
docs/                    開發手冊、Google 雲端設定、測試報告
```

架構重點：UI 只透過 `AppState` 存取資料；資料層以 Repository 介面隔離，SQLite 在 Android 用 `sqflite`、在 Windows 用 `sqflite_common_ffi`，兩邊共用同一份 schema 與程式。每筆紀錄使用 UUID、軟刪除與 `sync_version`，為日後多裝置同步預留空間。

## 隱私

- 所有紀錄存在裝置本機；沒有自己的伺服器，也沒有任何統計或廣告追蹤。
- AI 分析只會把你當下送出的照片或文字傳給**你選擇的**訂閱服務；聊天時另外附上今天與昨天吃的項目、前 7 天每日合計、本週與上週平均、今天的運動和目標（不含體重與體脂）；趨勢摘要只傳彙總平均。
- 雲端備份只放在**你自己的** Google 雲端硬碟 App 專用資料夾，其他 App 看不到。
- 照片不會存進資料庫；分析紀錄只保留圖片的 SHA-256 指紋。
- 開啟 App 時會向 GitHub 查一次有沒有新版（不含你的任何資料），可在「我的 → 關於」關閉。
- 完整內容見[隱私權政策](https://oufei0508.github.io/huchi/privacy.html)。

## 已知限制

- Claude 訂閱只能在 Windows 使用（需要官方 Claude Code；Anthropic 不允許第三方 App 代為登入 Claude 帳號）。
- 「Sign in with ChatGPT」在 OpenAI 端屬預覽功能，能否使用取決於帳號方案與額度。
- 從原始碼自行建置的版本沒有內建 Google 用戶端，要用雲端備份請照 [設定說明](docs/GOOGLE_DRIVE_SETUP.md) 建立自己的；官方安裝檔可以直接登入。
- iOS 版的專案設定已建立，但尚未在 macOS／Xcode 上編譯驗證。
- 營養與能量數字都是估計值，不能取代醫師或營養師的建議。

## 文件

- [開發與使用手冊](docs/DEVELOPMENT.md)：完整功能說明、建置、簽章、安裝、AI 來源細節
- [Google 雲端設定](docs/GOOGLE_DRIVE_SETUP.md)
- [測試報告](docs/TEST_REPORT.md)：每個版本實際做了哪些檢查、哪些尚未驗證
- [更新紀錄](CHANGELOG.md)

## 致謝

- 介面角色「小狐狸」的圖由 Codex 依角色設定原創繪製（[製作報告](design/fox/REPORT.md)）。
- 使用 [Flutter](https://flutter.dev) 與 `provider`、`sqflite`、`fl_chart`、`google_sign_in`、`flutter_secure_storage`、`image_picker`、`timezone` 等套件。

## 授權

- **程式碼**：[MIT 授權](LICENSE)，可以自由使用、修改與散布，保留授權聲明即可。
- **小狐狸的圖、App 圖示與截圖**：不在 MIT 範圍內，[保留所有權利](LICENSE-ART.md)。發布自己的修改版時，請換成自己的圖。
