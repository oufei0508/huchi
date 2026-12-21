# 狐吃：開發與使用手冊

飲食與體態健康追蹤。**一套 Flutter／Dart 程式**同時產生 Windows 桌面版與 Android APK，共用 UI、資料模型、SQLite schema、Repository、計算、Validation、AI Provider 與登入流程；iOS target 已建立並共用同一份程式碼，尚未在 macOS／Xcode 上編譯驗證。

- 版本：1.15.0（versionCode 22）。1.15.0 每週平均、聊天看得到今天吃的每一項；1.14.2「趨勢」併入「體態」分頁（底部剩 6 個分頁）；1.14.1 手機底部移除重複的「AI 分析」按鈕；1.14.0 運動紀錄、訓練菜單、拍照記運動與 AI 排菜單（資料庫第 4 版）；1.13.2 長對話送出前精簡、回覆串流時自動捲動；1.13.1 聊天不再顯示 ** 等符號；1.13.0 定時提醒與掃條碼；1.12.0 可自訂 AI 人設；1.11.1 目標日期顯示修正與專案整理；1.11.0 聊天依日期存檔（只存文字）；1.10.0 新增「問小狐狸」聊天室；1.9.0 新增「我的」分頁（目標體重、身體資訊、基礎代謝與每日消耗）；1.8.0 Google 雲端硬碟自動同步，不用再自己填 Client ID；1.7.1 修正手機上 ChatGPT 登入最後一步連不上 OpenAI 的問題；1.7.0 改為個人所有的身分（App ID `dev.oufei.huchi`，見下方「從 1.6.0 以前的版本更新」）；1.6.0 食物分析一次可放多張照片；1.5.0 手機自動備份；1.4.0 改名「狐吃」並換上小狐狸主題（見下方「名稱與角色」）；1.3.0 release APK 依手機晶片分開打包，下載檔從約 67 MB 降到約 22 MB；1.2.0 手機版 AI 分析可直接拍照，照片送出前自動縮小；1.1.0 新增「Claude 訂閱」分析來源，並完整保留「GPT 訂閱」
- 實測工具鏈：Flutter 3.47.6（stable）／Dart 3.13.5、JDK 21、Android SDK 36、Visual Studio 2026（MSVC v14.51）
- 測試與建置的實際結果見 [TEST_REPORT.md](TEST_REPORT.md)；Google 雲端備份的設定見 [GOOGLE_DRIVE_SETUP.md](GOOGLE_DRIVE_SETUP.md)

「訂閱制」在這裡的意思是：**用你已經有的訂閱**來分析食物照片與文字——可選「GPT 訂閱」（ChatGPT 帳號）或「Claude 訂閱」（Claude 方案，經由這台電腦上的官方 Claude Code）。本程式不販售會員、沒有付款功能，也不使用另外付費的 API Key。

## 名稱與角色

1.4.0 起 App 名稱是「狐吃」，介面角色是**小狐狸**（狐狸神社的神使）：
- 配色取自她的設定：櫻花粉（頭髮與尾巴）、和服的米白與金色。深色模式同樣適用。
- 首頁有她的對話泡泡；圖示、標題列與空白畫面也都換成她。
- 圖是 **Codex 依角色設定原創繪製的 Q 版圖**，有得意、開心、溫柔三種表情，再加上 App 圖示。原圖（1024 px）、需求與 Codex 的製作報告在 `design/fox/`；App 內用的是縮成 512 px 的 `assets/fox/`。Codex 的報告確認：沒有把 3D 模型的截圖交給生圖工具，也沒有描圖，只從那張圖擷取了顏色。
- 說話用她的口吻（叫你老大、自稱本神使），但只吐槽「忘了記錄」「熬夜」這類操作。熱量超過目標時，她一律用溫和的口吻；體重、體脂和身材她從不評論。這條規則有測試守著（`test/fox_lines_test.dart`）。
- 只改了名稱與外觀：App ID、資料位置、備份格式都沒變，直接覆蓋安裝即可，紀錄都會保留。
- 換圖示原圖（`design/fox/icon_*.png`）後，執行 `python tool/make_icons.py`（需要 Pillow）重新產生 Android、Windows、iOS 各尺寸。

## 從 1.6.0 以前的版本更新（身分變更）

1.7.0 起狐吃改用你個人的身分：Android App ID 從 `app.claudebuild.shiji` 改為 `dev.oufei.huchi`，Windows 資料夾從 `%APPDATA%\ClaudeBuild\Shiji` 改為 `%APPDATA%\Oufei\Huchi`，備份格式識別改為 `huchi.backup`。

- **Windows**：第一次開新版時，會自動把舊資料夾的資料（紀錄、復原副本、加密的登入資料）複製到新資料夾，舊資料夾保留不動。新資料夾已經有資料時不會覆蓋。
- **Android**：App ID 不同，手機會把新版當成另一個 App，舊的「狐吃」不會被取代，資料也不會自動搬過去。步驟：
  1. 在舊的狐吃按「設定 → 匯出 JSON 備份」。
  2. 安裝新版，開啟後按「設定 → 從 JSON 還原」，選剛才的檔案。
  3. 確認紀錄都在，再解除安裝舊的狐吃。ChatGPT 需重新登入。
- 舊版匯出的 JSON 備份（`shiji-claude.backup`）新版仍可還原。

## 手機自動備份（Android，1.5.0 起）

狐吃使用 Android 內建的 Google 備份，不需要任何設定：
- 手機「設定 → Google → 備份」開著時，Android 大約每天一次（充電、連 Wi-Fi、閒置時）把紀錄資料庫備份到你的 Google 帳號。
- 換新手機時，登入同一個 Google 帳號並從備份還原，再安裝狐吃，紀錄就會回來；用「從舊手機複製資料」也一樣。
- 只備份 `shiji.db`（飲食、體態、目標、常用食物、設定）。ChatGPT／Google 的登入憑證**不備份**：它們用這支手機的硬體金鑰加密，別支手機解不開；還原後重新登入即可。
- 限制：只保留最新一份、單一 App 上限 25 MB、何時執行由 Android 決定。需要回到某一天的資料時，請用「匯出 JSON 備份」或 Google 雲端備份（可保留多個版本）。
- 規則檔：`android/app/src/main/res/xml/data_extraction_rules.xml`（Android 12+）與 `backup_rules.xml`（Android 11 以下）。

## 與其他「食記」並存

這一版使用自己的身分，不會讀取、覆蓋或影響其他版本的資料：

| 項目 | 這一版 |
|---|---|
| Android applicationId | `dev.oufei.huchi` |
| Windows 資料目錄 | `%APPDATA%\Oufei\Huchi\`（`shiji.db`、復原副本、加密的憑證檔） |
| Android 資料 | App 私有儲存空間（`/data/data/dev.oufei.huchi/`） |
| 登入返回連結 | `huchi://auth/return` |
| 備份檔格式識別 | `huchi.backup` |
| Release 簽章 | 本機另行產生的金鑰（見下方「Release APK 簽署」） |

Windows 的資料目錄由執行檔版本資訊的 CompanyName／ProductName 決定，所以把 `狐吃.exe` 換資料夾或改檔名都不會換資料位置。

補充一點透明說明：Windows 上的 `flutter_secure_storage` 套件把「加密金鑰」放在使用者的認證管理員裡，該項目名稱由套件固定，同一位 Windows 使用者的所有採用此套件的程式會共用同一把金鑰；各程式的**加密資料檔**仍各自存放在自己的資料目錄，互不讀寫。

## 功能

**記錄（全部離線可用）**

- 飲食：新增／修改／刪除；餐別（早餐、午餐、晚餐、點心）；份量、熱量、蛋白質、脂肪、碳水，以及選填的纖維、糖、鈉、時間、備註。
- 快速輸入：數字鍵盤、按「下一步」自動跳欄、常用／最近食品一鍵帶入、輸入名稱片段（如「雞胸」）即列出食品庫項目、由三大營養素估算熱量。
- 改份量時營養**按比例換算**（內部保留完整精度）。
- 食品庫（FoodPreset）：記錄時自動累積，依使用次數與最近使用時間排序；可搜尋、標記常用、修改、刪除。
- 補登任一天；複製前一天、複製上一餐（先預覽筆數與合計、可指定餐別）、複製單筆。
- 搜尋食物名稱或備註、餐別篩選、可搜尋所有日期。
- 體態：體重、量測體脂率；自動計算 BMI 與脂肪量。同一天多筆先取當日平均。

**統計**

- 首頁：今日體重、7 日平均體重、體脂率、BMI、今日熱量與三大營養素的完成率、剩餘／超出量、分餐合計。
- 每日營養目標**雙向連動**：改蛋白質／脂肪／碳水克數 → 熱量依 4／9／4 kcal/g 重算；改熱量 → 三項克數依目前比例調整。畫面顯示最多兩位小數，儲存保留完整精度，反覆修改不會累積誤差。
- 每日結算時間＋IANA 時區：例如設 04:00，凌晨的宵夜算在前一天。日光節約日不會被硬算成 24 小時。
- 趨勢：體重 7／14／30 日平均、週比較（近 7 天對前 7 天）、線性趨勢（以實際相隔天數做最小平方）、體重與體脂折線圖、每週平均（`WeekReport`：週一到週日，只平均有紀錄的日子，今天預設不算）與每日熱量柱狀圖。**缺測日不補 0、也不沿用前值。**

**AI（需要網路與你自己的訂閱）**

- 兩個分析來源，可在「AI」頁或「設定」頁隨時切換：
  - **GPT 訂閱**：以 ChatGPT 帳號在系統瀏覽器登入，Windows 與 Android 都可使用。
  - **Claude 訂閱**：使用這台電腦上已安裝並登入的官方 Claude Code。**目前只有 Windows 版可用**；Android 版會顯示「尚未支援」與原因。
- 兩個來源各自登入、各自選模型；切換只改變「目前用哪一個」，不會登出另一個，也不影響任何紀錄。分析只送往目前選擇的來源，失敗就是失敗，**不會自動改用另一個**。
- 兩個來源使用同一份結果格式與同一套「草稿 → 修改 → 確認」流程；每筆分析都記錄來源與模型，寫入的飲食備註會標示「AI 估算（GPT 訂閱）」或「AI 估算（Claude 訂閱）」。
- 手機版可按「拍照」直接用相機拍食物或體脂報告，也可從相簿選。照片送出前會自動縮小到長邊 2048 像素、轉成 JPEG（通常只剩幾百 KB），上傳更快，也不會超過分析服務的大小上限。若 Android 在拍照時把狐吃關掉，下次打開 AI 頁會自動取回那張照片。電腦版沒有相機按鈕，照片從檔案選取，不縮小。
- 食物照片或文字 → 估算名稱、份量、熱量、蛋白質、脂肪、碳水。同一餐最多可放 4 張照片（整桌菜、不同角度、營養標示），會一起送出分析，並提醒 AI 同一份食物在多張照片出現時只算一次。手機上「拍照」每次加一張，「相簿」可一次選多張；電腦上可一次選多個檔案。體脂報告讀取仍是一次一張。結果是**草稿**：可逐項修改或移除，按「確認寫入」並再次確認後才成為正式飲食紀錄。
- 體脂報告讀取：只讀出報告上印出的體重與體脂率，讀出後開啟一般的體態表單讓你核對，儲存才算確認。
- 趨勢摘要：只傳送彙總後的平均與目標，不傳逐筆紀錄。

**資料**

- JSON 完整備份／還原（先驗證、再保存本機復原副本、最後在單一交易內整份取代）。
- Google Drive App 專用空間備份：上傳、多版本清單、下載、大小與 SHA-256 校驗、確認後還原。
- 飲食與體態 CSV 匯出（UTF-8 BOM，可直接用 Excel 開啟）。
- 深色／淺色／跟隨系統；手機與桌面各自的版面；App 內使用說明；所有輸入都有檢查。

## 直接使用發行檔

- **Windows**：把 `狐吃-Windows.zip` **整包解壓縮**，執行資料夾內的 `狐吃.exe`（不能只複製 exe，需要旁邊的 DLL 與 `data\`）。需要 64 位元 Windows 10／11；若啟動時提示缺少 `VCRUNTIME140.dll` 等檔案，請安裝 Microsoft 官方的 [Visual C++ x64 可轉散發套件](https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist)。這是免安裝的 portable 版，沒有製作安裝精靈。
- **Android**：見下方「安裝到 Android 手機」。

## 日常使用

1. **設定**頁：填身高、每日營養目標、時區與每日結算時間，按「儲存設定」。
2. **新增飲食**：手機在首頁／飲食／體態頁底部有固定的「新增飲食」「新增體重」「AI 分析」；桌面在首頁右上與各頁上方。
3. **飲食**頁：左右箭頭或點日期切換紀錄日；右上「⋮」有複製前一天、複製上一餐、食品庫。
4. **體態**頁：量測清單與當日平均；點一筆可修改。
5. **趨勢**頁：體重／體脂／營養圖表與平均。
6. **AI**頁：先選分析來源。GPT 訂閱：按 Continue with ChatGPT 登入 → 讀取模型 → 分析。Claude 訂閱（Windows）：見下方「Claude 訂閱分析」。
7. 換手機或換電腦：在舊裝置「匯出 JSON 備份」，在新裝置「從 JSON 還原」；或使用 Google Drive 備份。

還原是**整份取代，不是合併**。還原前的資料會自動存成本機復原副本，可用「還原上次本機副本」回復。

---

# 從原始碼建置

## 1. 安裝 Flutter（Windows）

1. 安裝 [Git for Windows](https://git-scm.com/download/win)。
2. 依 [Flutter 官方安裝說明](https://docs.flutter.dev/get-started/install/windows) 下載 stable SDK，解壓到沒有空白與特殊權限的路徑（例如 `C:\dev\flutter`，不要放在 `Program Files`），把 `C:\dev\flutter\bin` 加入使用者 PATH。本專案以 Flutter 3.47.6 驗證；較新的 stable 通常可用。
3. 建置 Windows 版需要 [Visual Studio](https://visualstudio.microsoft.com/)（Community 即可）並勾選工作負載 **使用 C++ 的桌面開發**。請確認同時安裝了 **C++ ATL**（個別元件「適用於最新 v14x 建置工具的 C++ ATL」）：安全儲存套件的 Windows 原生碼需要 `atlstr.h`。
4. 建議開啟 Windows 的 **開發人員模式**（設定 → 系統 → 開發人員專用），Flutter 需要它來建立外掛的符號連結。無法開啟時見下方「沒有開發人員模式」。
5. 檢查：

```powershell
flutter --version
flutter doctor -v
flutter config --enable-windows-desktop
```

## 2. 設定 Android SDK

1. 安裝 [Android Studio](https://developer.android.com/studio)。首次啟動的精靈會安裝 Android SDK。
2. 在 **SDK Manager** 確認安裝：Android SDK Platform 36、Android SDK Build-Tools、Android SDK Platform-Tools、Android SDK Command-line Tools (latest)。NDK 與 CMake 會在第一次建置時由 Gradle 依需要自動下載（需連網）。
3. JDK 使用 Android Studio 內附的（`…\Android Studio\jbr`）或另外安裝的 JDK 17／21。
4. 告訴 Flutter 位置並接受授權：

```powershell
flutter config --android-sdk "$env:LOCALAPPDATA\Android\Sdk"
flutter config --jdk-dir "C:\Program Files\Android\Android Studio\jbr"
flutter doctor --android-licenses
flutter doctor -v
```

`flutter doctor` 的 Android toolchain 項目顯示打勾即完成。

> **這台電腦的現成工具鏈**：Flutter、Android SDK、JDK 21 已存在於 `C:\Users\Oufei\Documents\Codex\2026-10-04\new-chat\work\toolchains`。在 PowerShell 執行 `. E:\cluade\env.ps1`（注意前面的點與空白）就會把它們設到目前視窗的環境變數，不會改動系統設定。換一台電腦請照上面步驟安裝。

## 3. 取得套件

```powershell
cd shiji
flutter pub get
```

**沒有開發人員模式時**，Flutter 無法為 Windows 外掛建立符號連結：`flutter pub get` 可能在最後顯示「Building with plugins requires symlink support」，也可能看似成功、但之後建置 Windows 版時才失敗。套件本身其實已經解析完成，只差連結；改用不需要管理員權限的目錄連接（junction）補上即可：

```powershell
powershell -ExecutionPolicy Bypass -File tool\link_plugins.ps1
flutter pub get --offline
```

之後一般的建置命令都能使用。新增或升級外掛後再跑一次這兩行。使用 `tool\build.ps1` 時不必手動處理，腳本每次都會自動補齊連結。

## 4. 檢查與測試

```powershell
flutter analyze
flutter test
```

在真實平台上跑原生整合測試（使用平台真正的 SQLite、資料目錄與安全儲存；用自己的暫存資料庫，不連網、不碰真實帳號）：

```powershell
flutter test integration_test/native_flow_test.dart -d windows
flutter devices                      # 找出 Android 裝置或模擬器的 ID
flutter test integration_test/native_flow_test.dart -d <裝置ID>
```

## 5. 建置 Windows 版

```powershell
flutter build windows --release
```

輸出：`build\windows\x64\runner\Release\`（`shiji.exe`、數個 DLL、`data\`）。發行時要帶整個資料夾。打包腳本會把 exe 改名為 `狐吃.exe` 並壓成 ZIP；改名不影響資料位置。

開發時直接執行：`flutter run -d windows`

## 6. 建置 debug APK

```powershell
flutter build apk --debug
```

輸出位置：`build\app\outputs\flutter-apk\app-debug.apk`

debug APK 以 Android 的 debug 金鑰簽署、體積較大、效能較差，只適合開發測試。

## 7. 建置 release APK

```powershell
flutter build apk --release --split-per-abi
```

輸出位置：`build\app\outputs\flutter-apk\`，每種手機晶片一個檔：

| 檔案 | 適用 | 大小（1.3.0） |
|---|---|---|
| `app-arm64-v8a-release.apk`（發行包內為 `狐吃-release-arm64-v8a.apk`） | 近年幾乎所有 Android 手機，**不確定就裝這個** | 約 22 MB |
| `app-armeabi-v7a-release.apk`（發行包內為 `狐吃-release-armeabi-v7a.apk`） | 較舊的 32 位元手機；arm64 版裝不上時改用 | 約 20 MB |
| `app-x86_64-release.apk` | 電腦上的 Android 模擬器（不放進發行包） | 約 24 MB |

以前的單一 APK 把三種晶片的程式都包在一起，約 67 MB；手機只會用到其中一種，所以分開打包。若裝錯晶片，系統會顯示「應用程式未安裝」，不會裝壞。不加 `--split-per-abi` 仍可建出單一 APK。

`android/gradle.properties` 設了 `force-version-code-ignoring-abi=true`，所有拆分檔與 debug APK 用同一個 versionCode（`pubspec.yaml` 裡 `+` 後的數字），彼此可以互相覆蓋更新。最低支援 Android 7.0（API 24），target SDK 36。

> 請用一般的 `flutter build apk --release --split-per-abi`，**不要加 `--no-pub`**。跑過整合測試或 debug 建置後，Flutter 需要重新產生外掛註冊檔，否則 release 會因為找不到測試用外掛而編譯失敗。
>
> **圖示空白時**：Flutter 會把 Material 圖示字型裁成只含 App 用到的圖示，但這一步有快取；程式新增了圖示之後，舊的裁切結果可能被沿用，新圖示在 release 版顯示成空白。刪除 `build\flutter_assets` 後重新建置即可。`tool\build.ps1` 每次都會先做這件事。

一次完成檢查、兩個平台的建置與打包：

```powershell
powershell -ExecutionPolicy Bypass -File tool\build.ps1 -Target all
# 也可分開：-Target checks | windows | android | package
```

打包結果放在專案上一層的 `dist\`。

### Release APK 簽署

Android 規定：**更新已安裝的 App 必須使用同一把簽署金鑰**。

- 這台電腦已為本專案產生一把私有的 release 金鑰：`android\local-release.jks`，密碼在 `android\key.properties`。兩個檔案都被 `.gitignore` 排除，也**不在**原始碼 ZIP 裡。
- **請自行把這兩個檔案備份到安全的地方。** 遺失後就無法再對已安裝的 release 版做覆蓋更新（只能先備份資料、解除安裝、再裝新簽章的版本）。不要公開金鑰，也不要把密碼貼到聊天或版本庫。
- 沒有 `android\key.properties` 時，release 建置會退回使用 debug 金鑰，只適合自己測試。

在另一台電腦建立自己的金鑰：

```powershell
keytool -genkeypair -keystore android\upload-keystore.jks -storetype PKCS12 -alias upload -keyalg RSA -keysize 3072 -validity 10000
```

然後建立 `android\key.properties`（以下是占位符，請換成你自己的值）：

```properties
storePassword=你的密碼
keyPassword=你的密碼
keyAlias=upload
storeFile=upload-keystore.jks
```

`storeFile` 是相對於 `android\` 目錄的路徑。若要上架 Google Play，請改建置 App Bundle（`flutter build appbundle --release`）並依 [Flutter 的 Android 發行說明](https://docs.flutter.dev/deployment/android) 設定 Play App Signing。

## 8. 安裝到 Android 手機

**方法一：直接在手機上安裝**

1. 把 APK 傳到手機（USB 複製、雲端硬碟、傳訊軟體皆可）。
2. 在手機的檔案管理員點開 APK。
3. 系統會要求允許該 App「安裝未知應用程式」，允許後按「安裝」。Play Protect 若詢問是否掃描，可依個人判斷選擇。

**方法二：用 USB 與 adb**

1. 手機「設定 → 關於手機」連點「版本號碼」7 次開啟開發人員選項，再到「開發人員選項」開啟 **USB 偵錯**。
2. 接上 USB，手機上允許這台電腦偵錯。
3. 執行：

```powershell
adb devices
adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

`adb` 在 Android SDK 的 `platform-tools\` 裡。

## 9. 更新已安裝的版本

1. （建議）先在 App 內「匯出 JSON 備份」。
2. 在 `pubspec.yaml` 提高版本，例如 `version: 1.3.0+4` → `version: 1.3.1+5`。`+` 後面的數字是 versionCode，**每次發行都要比上一版大**。
3. 用**同一個 applicationId 與同一把金鑰**重新建置 release APK。
4. 直接安裝覆蓋：手機上點開新 APK 選「更新」，或 `adb install -r app-arm64-v8a-release.apk`。覆蓋安裝會保留 App 內的資料。

常見錯誤：

| 訊息 | 原因與處理 |
|---|---|
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE`／「應用程式未安裝」 | 新舊 APK 的簽章不同（例如手機上是 debug 版、要裝 release 版）。先匯出 JSON 備份 → 解除安裝舊版（會刪除 App 資料）→ 安裝新版 → 從 JSON 還原。 |
| `INSTALL_FAILED_VERSION_DOWNGRADE` | 新 APK 的 versionCode 比手機上的小。提高 versionCode 重新建置。 |

debug 與 release 的 applicationId 相同、簽章不同，所以兩者不能同時安裝，也不能互相覆蓋。

---

# Claude 訂閱分析（Windows）

## 使用前準備

1. 需要 Claude Pro、Max、Team 或 Enterprise 方案（免費方案不含 Claude Code）。
2. 在這台 Windows 電腦安裝**官方的 Claude Code**（擇一，在 PowerShell 執行）。狐吃不會替你下載或內附它：

   ```powershell
   winget install Anthropic.ClaudeCode
   ```

   ```powershell
   irm https://claude.ai/install.ps1 | iex
   ```

3. 開新的終端機，以 **Claude 訂閱帳號**登入（不要加 `--console`，那是改用 API 計費）：

   ```powershell
   claude auth login
   ```

4. 開啟狐吃 →「AI」頁 → 分析來源選「Claude 訂閱」→ 按「重新檢查」。顯示「可以使用」後即可分析。也可以直接在狐吃按「在終端機登入 Claude Code」，它會開啟終端機執行上面同一個指令。

狐吃會依序在這些位置尋找 `claude.exe`：原生安裝（`%USERPROFILE%\.local\bin`）、winget、npm 全域安裝、`PATH`。裝在別處時，在 Claude 卡片的「進階」填入完整路徑。

## 它實際做了什麼

每次分析，狐吃在自己的空資料夾（`%APPDATA%\Oufei\Huchi\claude-work`）執行一次官方 CLI 的非互動模式：

```text
claude -p --output-format stream-json --verbose --input-format stream-json
       --system-prompt-file <提示檔> --tools "" --disallowedTools "mcp__*" --strict-mcp-config
       --safe-mode --permission-mode dontAsk --max-turns 1 --no-session-persistence [--model <別名>]
```

- 文字與照片（base64）從標準輸入送入，結果從輸出的 `result` 事件讀回，再走與 GPT 相同的解析與確認流程。
- `--tools ""` 加上停用 MCP：模型沒有任何工具，**不能讀取你電腦上的檔案，也不能執行指令**。
- `--safe-mode`：不載入你的 hooks、外掛、MCP、技能、記憶與 CLAUDE.md，但保留登入。
- 不使用 `--bare`：官方文件載明 bare 模式不會使用訂閱登入。
- 不保存工作階段（`--no-session-persistence`）。

## 如何確保用的是訂閱、不會另外計費

官方文件載明 Claude Code 會優先使用環境變數裡的 API Key（非互動模式下「只要存在就一定使用」），之後才輪到訂閱登入。因此狐吃：

1. 啟動 Claude Code 前，從子行程的環境**移除所有 `ANTHROPIC*` 與 `CLAUDE*` 變數**（包含 `ANTHROPIC_API_KEY`、`ANTHROPIC_AUTH_TOKEN`、`ANTHROPIC_BASE_URL`、`CLAUDE_CODE_USE_BEDROCK` 等），只保留 `CLAUDE_CONFIG_DIR`、`CLAUDE_CODE_GIT_BASH_PATH`，以及你自己用 `claude setup-token` 產生的訂閱權杖 `CLAUDE_CODE_OAUTH_TOKEN`。
2. **每次分析前**執行 `claude auth status`，只有 `authMethod` 是 `claude.ai` 或 `oauth_token`（訂閱登入）才繼續；若是 `api_key`、`api_key_helper` 或 `third_party`，直接拒絕並說明原因，不會發出任何請求。
3. 執行後再檢查輸出回報的金鑰來源，若顯示使用了 API Key 就捨棄結果。
4. 狐吃本身沒有任何輸入 Claude API Key 的地方。

依官方支援文章（2026-06-15 更新），Agent SDK、`claude -p` 與第三方 App 的用量目前仍計入訂閱的用量上限；該文同時記載一項已暫停的變更（改以每月 Agent SDK 額度計算）。實際計量以 Anthropic 當下的公告與你的帳號設定為準，狐吃無法得知或改變帳號端的任何付費設定。

## 登入與憑證

- Anthropic 的條款不允許第三方程式自行提供 Claude 帳號登入，或收集、保存、轉手登入憑證；登入必須在 Anthropic 自己的流程完成。所以狐吃**沒有**內建的 Claude 登入畫面，**不讀取** `%USERPROFILE%\.claude\.credentials.json`，也不保存任何 Claude 權杖。它只顯示 `claude auth status` 回報的狀態。
- 「登出 Claude Code」會在終端機執行 `claude auth logout`，登出的是這台電腦上的整個 Claude Code，不只是狐吃。
- GPT 訂閱的登入（狐吃內的 OAuth）與 Claude 的登入（Claude Code 內）彼此獨立。
- 狐吃唯一保存的 Claude 相關設定是你選填的 `claude.exe` 路徑（存在本機安全儲存，不進資料庫與備份）。選擇的來源與模型別名屬於一般設定，會隨 JSON 備份移轉。

## 模型

Claude Code 沒有「列出此帳號可用模型」的指令，所以選單提供官方文件記載的別名：預設（依 Claude Code 設定）、`sonnet`、`opus`、`haiku`、`fable`。帳號不能使用的別名會在分析時回報錯誤。每筆分析記錄的是 Claude Code 實際回報使用的模型 ID。

## 限制與驗證狀態

- **Android／iOS 不支援**。官方的 Claude Code 與 Agent SDK 只支援 macOS、Windows、Linux；加上前述條款，手機 App 不能自行登入或持有你的 Claude 憑證。Android 版仍會顯示這個選項，但標示「此平台尚未支援」並說明原因，分析按鈕停用，可一鍵改回 GPT 訂閱。
- 沒有實作「手機透過家中電腦轉送」的橋接。那不是官方支援的路徑，而且會讓電腦上的程式變成代轉訂閱請求的網路服務；是否要做請自行評估。
- 這是給你**自己**使用的整合：你的電腦、你自己安裝並登入的 Claude Code。Anthropic 的文件說明，未經核准的第三方產品不得向其使用者提供 Claude.ai 登入或訂閱額度；若要把這個程式發布給其他人使用，Claude 這部分需要改用 API Key 或取得 Anthropic 核准。
- 圖片上限約 3.5 MB（Claude 對 base64 圖片的大小限制），超過請先縮小。
- 官方文件預告 `--bare` 將來會成為 `-p` 的預設；屆時訂閱登入在 `-p` 下的行為可能改變，這個整合可能需要跟著調整。
- **已實測**：以真實的 Claude Code 2.1.288（Windows）執行版本查詢、`claude auth status`，以及上面那整串 `claude -p` 參數（含圖片輸入）——在**未登入**狀態下，確認參數全部被接受、沒有任何工具與 MCP 被載入、「尚未登入」能被正確辨識為失敗。也實際開啟過終端機執行指令。
- **尚未驗證**：這台電腦上的 Claude Code 在獨立環境下沒有登入，所以**真實的訂閱推論（文字與圖片）、已登入時 `auth status` 的實際欄位、額度用盡時的訊息，都需要你登入後驗收**。詳見 [TEST_REPORT.md](TEST_REPORT.md)。

官方參考：
[使用 Claude 方案搭配 Agent SDK](https://support.claude.com/en/articles/15036540-use-the-claude-agent-sdk-with-your-claude-plan)、
[以程式執行 Claude Code](https://code.claude.com/docs/en/headless)、
[CLI 參考](https://code.claude.com/docs/en/cli-reference)、
[認證](https://code.claude.com/docs/en/authentication)、
[法律與合規](https://code.claude.com/docs/en/legal-and-compliance)、
[安裝與系統需求](https://code.claude.com/docs/en/setup)。

---

# ChatGPT 登入與 AI 分析

狐吃採用 OpenAI 公開文件中的 **Sign in with ChatGPT**（開放原始碼／個人本機 App 的流程）。實作時（2026-10-06）核對的官方頁面：

- 登入與註冊：<https://developers.openai.com/siwc/token-sharing-open-source/sign-in>
- 帳號與 session：<https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions>
- 權杖：<https://developers.openai.com/siwc/token-sharing-open-source/token-reference>
- 模型與推論：<https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference>
- 預覽限制：<https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations>
- 端點來源：<https://auth.openai.com/.well-known/openid-configuration>

實作內容（Windows 與 Android 使用同一段 Dart 程式）：

- 在**系統瀏覽器**登入；沒有 WebView，App 不會看到你的密碼，不讀取 Cookie，也不讀其他程式的權杖。
- 第一次登入以 `client_id=dynamic_agent_client` 進行動態註冊，並帶 App 名稱 `agent_name_hint`；回呼帶回核發的 client id，之後以它重新授權（重新授權時依文件省略 `agent_name_hint`）。
- 每台裝置固定一個 `ext_agent_host_id`，格式為 `urn:uuid:<UUID>`，在第一次登入前產生並保存。
- 每個 ChatGPT 帳號各自保存一筆註冊（核發的 client id＋已驗證的帳號身分），可在 AI 頁選擇既有帳號或「新增其他帳號」。登入結果若屬於另一個帳號或另一個 client id 會被拒絕，不會覆寫既有註冊。換帳號後會重新讀取模型清單。
- PKCE（S256）、每次全新的 `state` 與 `nonce`。
- 回呼位址固定為 `http://127.0.0.1:<隨機埠>/auth/callback`——依文件只有埠號可以變動，scheme、主機與路徑不可更改，所以 **Android 也使用 loopback**，沒有改用自訂 scheme 接收授權碼。
- Android 的登入完成頁上有「返回 狐吃」連結（`huchi://auth/return`），它只負責把 App 叫回前景，**不攜帶任何 OAuth 資料**；Flutter 的 deep link 路由已關閉，連結不會改變畫面。
- 驗證 ID token：以 OpenAI 公布的 JWKS 驗 RS256 簽章，檢查 issuer、audience（核發的 client id）、期限、nonce；同一註冊再次登入時 subject 必須相同。
- 檢查實際授予的 scope 含 `chatgpt.tokens.use.direct`，否則不建立登入。
- access／refresh／ID token 只存在安全儲存（Android：Keystore 保護的加密儲存；Windows：以認證管理員保管金鑰的加密檔）。不寫入 SQLite、JSON 備份、CSV 或記錄檔。
- 權杖更新會輪替 refresh token，因此同時多個請求只會共用一次更新；`invalid_grant` 時清除本機登入。
- 登出時先向 OpenAI 撤銷 refresh token，再清除本機權杖；若無法確認撤銷會提示你到 ChatGPT 設定解除連線。登出後不保留 ID token，因此之後登入不會送出 `id_token_hint`（依文件，該提示只在未登出而工作階段失效時使用，而且只送往授權端點）。
- 模型清單來自 `GET https://api.openai.com/v1/models` 中 `visibility` 為 `list` 的項目，**不寫死任何模型名稱**。
- 推論只呼叫公開的 Responses API，並依預覽限制帶 `store:false`、`stream:true`、陣列形式的 input；只有收到 `response.completed` 才視為成功，額度用盡、失敗或中斷都會顯示錯誤且不寫入任何資料。

**必須如實說明的限制：**

- 這項功能在 OpenAI 端標示為**預覽**，規格可能變動；需要符合資格的 ChatGPT 方案，並受該帳號的額度與可用模型限制。
- 開發過程中**沒有**用任何真實 ChatGPT 帳號登入，也沒有消耗任何人的訂閱額度。登入流程、權杖處理、SSE 解析與請求格式是以模擬的 OpenAI 端點做自動化測試。對真實端點只做過不登入的唯讀探測：discovery 與 JWKS 與程式假設一致；授權網址在使用 `urn:uuid:` 格式的 host id 時會被接受並轉到 OpenAI 登入頁（其他格式會被拒絕）。**登入之後的步驟——同意、回呼、換權杖、模型清單、文字與圖片推論——尚未驗證**，需要你本人在 AI 頁登入後實測。可編譯、模擬測試通過、登入頁打得開，都不等於真實訂閱呼叫可用。詳見 [TEST_REPORT.md](TEST_REPORT.md) 第 7 節。
- Android 上登入時 App 會暫時退到背景等待瀏覽器回呼。若系統在這段時間結束了 App，或超過 5 分鐘，請重新登入；這不會寫入任何飲食資料。
- 圖片會以 base64 內嵌在請求中送到 OpenAI；單張上限 12 MB，支援 JPG／PNG／WebP／GIF。App 本身只保存圖片的 SHA-256 摘要，不保存圖片。

---

# 資料與架構

```text
lib/
  main.dart                     啟動
  app/                          相依組裝、AppState、ViewState、響應式外殼、主題
  core/
    database/                   版本化 SQLite schema、平台資料目錄
    models/                     具型別的實體、Nutrition、AppSettings、嚴格的資料列讀取
    repositories/               Repository 介面、SqliteStore（LocalSQLiteRepository）、SyncRepository 預留
    services/                   純 Dart：日界線、營養／體態／趨勢計算、目標連動、Validation、
                                JSON 備份、CSV、安全儲存抽象、檔案選取抽象
  features/
    dashboard/  food_tracking/  body_metrics/  analytics/  settings/
    auth/                       PKCE、loopback 接收、JWT 驗證、ChatGPT 登入
    ai/                         AiProvider 介面、共用提示與解析、AiHub（兩個來源）、
                                ChatGptProvider（Responses + SSE）、AI 頁、來源切換
    ai/claude/                  官方 Claude Code CLI 的包裝（尋找、環境清理、狀態、執行、解析）、
                                ClaudeSubscriptionProvider、平台支援判斷
    cloud/                      Google 登入（桌面／Android）、Drive 備份、復原副本、雲端區塊 UI
    mobile/                     相機、條碼、提醒、Health Connect、Widget 的預留介面
  widgets/                      共用元件
test/                           單元與 Widget 測試
integration_test/               Windows／Android 原生整合測試
tool/                           建置、打包、外掛連結、圖示、截圖腳本
```

分層原則：UI 只認得 `AiProvider`、`AiAuth`、`CloudBackupRepository`、`DataStore` 等介面；計算、驗證都是不依賴 Flutter 與資料庫的純 Dart；憑證只經過 `SecretStore`。

**資料表**（六個，全部 `id TEXT PRIMARY KEY` 的 UUID v4，沒有 AUTOINCREMENT）：

`profile`、`settings`、`body_metrics`、`food_entries`、`food_presets`、`ai_analyses`

每個表都有 `created_at`、`updated_at`、`deleted_at`、`sync_version`。刪除是「軟刪除」（保留墓碑），為日後同步做準備。時間一律存 UTC 毫秒；「屬於哪一天」在讀取時依目前的時區與結算時間計算，所以變更結算時間不需要改寫任何資料。

`food_presets` 的欄位：id、name、serving_amount、serving_unit、calories、protein、fat、carbs、fiber、sugar、sodium、usage_count、last_used_at、favorite。

**計算規則**

- 日界線：以設定的 IANA 時區之「當地日曆日＋結算時間」為準；一天的起訖由日曆欄位建構，日光節約日為 23 或 25 小時。
- 體重平均：先把同一紀錄日的多筆取平均，再對「以今天為終點的 7／14／30 個日曆天」內有量測的日子取平均。
- 週比較：近 7 天平均 − 前 7 天平均；任一邊沒有資料即顯示資料不足。
- 趨勢：對視窗內的每日平均做最小平方直線，x 為實際天數差。
- BMI ＝ kg ÷ (cm ÷ 100)²；脂肪量 ＝ kg × 體脂% ÷ 100。體脂率只來自量測或報告讀取，不從外觀推估。BMI 分級採衛福部國健署成人標準（18.5／24／27／30／35）。
- 營養目標：熱量 ＝ 蛋白質×4 ＋ 脂肪×9 ＋ 碳水×4。這條規則用在「每日目標」；個別食物的熱量以你輸入或包裝標示為準。

**JSON 備份**包含六個表的所有資料列（含墓碑）。還原時逐列通過型別與範圍檢查、UUID 格式、id 不重複、參照存在、設定值與時區有效；未知欄位會被丟棄。全部通過後才進入單一交易取代資料。

**未來同步**：`SyncRepository` 介面已預留，資料列已具備比對所需欄位。真正實作時還需要定義擁有者驗證、衝突規則與墓碑清理，不能只信任裝置時間；第一版沒有綁定任何後端（Supabase／Firebase／自建 API 皆可日後接上）。

**Android 權限**（1.13.0 起）：`INTERNET`；`CAMERA`（掃條碼，第一次掃描時才詢問）；`POST_NOTIFICATIONS`（提醒，第一次開啟提醒時才詢問）、`RECEIVE_BOOT_COMPLETED` 與 `VIBRATE`（重開機後恢復提醒）。不需要精確鬧鐘權限。以下是舊版的說明：拍照是交給系統相機 App 處理（`image_picker`，Flutter 團隊維護），狐吃本身不要求相機權限（安全儲存套件附帶、本程式用不到的生物辨識權限已在 manifest 移除）。選圖與存檔都經由系統檔案選擇器，不要求廣泛的儲存權限。開啟了 Android 的 Google 備份，但**只備份紀錄資料庫**（`files/shiji.db`），見下方「手機自動備份」。

# 尚未實作／尚未驗證

- 真實 ChatGPT 帳號的登入與推論、真實 Claude 訂閱的推論（需先安裝並登入 Claude Code）、真實 Google 帳號的登入與 Drive 傳輸：需要本人登入／設定後驗收（細節見上文與 GOOGLE_DRIVE_SETUP.md）。
- Claude 訂閱分析在 Android／iOS 不支援（原因見「Claude 訂閱分析」）。
- 手機相機直接拍照、條碼掃描、通知與提醒、Google Health Connect（步數／睡眠／運動）、桌面小工具、自動雲端同步：只有 `features/mobile/capabilities.dart` 與 `SyncRepository` 的介面預留。目前食物照片是從相簿／檔案選取。
- iOS：共用程式碼與 target 已就緒（含顯示名稱與返回連結的 URL scheme），但需要 macOS、Xcode 與 CocoaPods 才能建置；Google 登入在 iOS 還需另外建立 iOS 用戶端並設定 URL scheme。未列為已驗證平台。
- Windows 只提供 portable ZIP，沒有安裝精靈，也沒有程式碼簽章（首次執行時 SmartScreen 可能提示）。
- 本程式是紀錄與計算工具，不提供醫療建議。
