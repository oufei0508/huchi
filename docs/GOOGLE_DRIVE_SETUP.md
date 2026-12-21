# Google Drive 雲端備份：從零開始設定

> **官方發布的安裝檔已經設定好了（1.8.0 起）**：開發者的 Google Cloud 專案裡已建好三個 OAuth 用戶端（Android release、給 Android 用的 Web、Windows 電腦版），並在建置時寫進 App。使用者只要在「設定 → Google Drive 雲端備份」按「使用 Google 帳號登入」，再打開「自動同步至 Google 雲端硬碟」即可，不需要再填任何 Client ID。
>
> - 用戶端 ID 與 Windows 用戶端密碼存在 `tool/google_oauth.local.json`，建置腳本會自動帶入；這個檔不會放進原始碼壓縮檔，也已列入 `.gitignore`。沒有這個檔的建置，App 會像以前一樣讓使用者自己填。
> - 同意畫面在 2026-12-22 改為**正式發布**（實際運作中）：任何 Google 帳號都能登入，授權也不再是 7 天失效。App 只要求 `openid`、`email`、`drive.appdata`，都屬於非機密範圍，所以不需要送 Google 審查。首頁與隱私權政策放在 GitHub Pages（`docs/index.html`、`docs/privacy.html`）。之前在測試狀態下登入的裝置，請在 App 內登出再登入一次。
> - debug APK 的簽章不同，沒有登記，所以 debug APK 無法登入 Google；請用 release APK。
>
> 以下是從零開始自己建立的完整步驟，給沒有這個設定檔的人參考。

狐吃（Claude 版）可以把完整 JSON 備份上傳到你自己 Google Drive 的「App 專用空間」，並在另一台裝置下載還原。

**為什麼需要設定？** 原始碼裡沒有任何人的 Google OAuth 憑證，自行建置的版本需要填自己的。你要用自己的 Google 帳號建立一個 Google Cloud 專案與 OAuth 用戶端，App 才能代表你存取你的 Drive。只有 Google 帳號、沒有 OAuth 用戶端是不夠的。全程免費，不需要信用卡，不需要 Firebase，也不需要 `google-services.json`。

**Windows 和 Android 必須使用同一個 Google Cloud 專案、登入同一個 Google 帳號**，兩邊才看得到同一個備份空間。

整個流程約 15 分鐘：

| 步驟 | 內容 | 用在哪 |
|---|---|---|
| 1 | 建立專案、啟用 Drive API | 兩個平台共用 |
| 2 | 設定 OAuth 同意畫面與測試使用者 | 兩個平台共用 |
| 3 | 建立「電腦版應用程式」用戶端 | Windows |
| 4 | 建立「Android」用戶端＋「網頁應用程式」用戶端 | Android |
| 5 | 在 App 內填入設定並登入 | 各裝置 |

> Google Cloud Console 的選單名稱偶爾會調整。若畫面與下列文字略有不同，以「API 和服務」「Google Auth platform／OAuth 同意畫面」「憑證／Clients」這幾個關鍵字尋找即可。

---

## 1. 建立 Google Cloud 專案並啟用 Drive API

1. 用你要存放備份的 Google 帳號開啟 <https://console.cloud.google.com/>。第一次使用需同意服務條款（請自行閱讀後決定）。
2. 點頁面頂端的專案選單 →「新增專案」。名稱自訂，例如「狐吃備份」。建立後確認頂端已切換到這個專案。
3. 左側選單「API 和服務」→「程式庫」，搜尋 **Google Drive API**，點進去按「啟用」。

## 2. 設定 OAuth 同意畫面

1. 左側選單開啟「Google Auth platform」（舊介面叫「OAuth 同意畫面」），按「開始」。
2. **App 資訊（Branding）**：App 名稱填「狐吃」，使用者支援電子郵件選你自己的信箱。
3. **目標對象（Audience）**：個人 Gmail 請選 **外部（External）**。（「內部」只適用於 Google Workspace 組織內的帳號。）
4. **聯絡資訊**：填你的電子郵件。同意 Google API 服務使用者資料政策後建立。
5. 回到 **Audience** 頁，發布狀態保持「測試中」，在 **測試使用者（Test users）** 加入你要登入的 Google 帳號（就是你自己）。沒加入的帳號登入時會被擋下。
6. **資料存取（Data Access）**→「新增或移除範圍」，勾選或手動加入：
   - `openid`
   - `.../auth/userinfo.email`
   - `https://www.googleapis.com/auth/drive.appdata`（「查看及管理這個應用程式在 Google 雲端硬碟中的設定資料」）

   狐吃只要求 App 專用資料空間，**不會**要求讀取你整個雲端硬碟。

> 「測試中」狀態下，Google 發出的授權（refresh token）約 7 天後會過期，屆時在 App 內重新登入即可，雲端上的備份不受影響。若想避免每週重登，可在 Audience 頁按「發布應用程式」改為「實際運作」；只用上述非敏感範圍、且只有你自己使用時，一般不需要送審，但登入時可能看到「這個應用程式未經 Google 驗證」的提示。是否發布請自行評估。

## 3. Windows：建立「電腦版應用程式」用戶端

1. 「Google Auth platform」→「用戶端（Clients）」→「建立用戶端」。（舊介面：「API 和服務」→「憑證」→「建立憑證」→「OAuth 用戶端 ID」。）
2. 應用程式類型選 **電腦版應用程式（Desktop app）**，名稱自訂（例如「狐吃 Windows」）→ 建立。
3. 在完成對話框按 **下載 JSON**。檔案內容開頭應是 `{"installed":{"client_id":"…","client_secret":"…"`。
   Client Secret 只在建立當下可以完整下載／複製，請當場存好；遺失時可在該用戶端頁面新增一組密鑰。
4. 開啟 Windows 版狐吃 →「設定」→「Google Drive 雲端備份」→ **Google 雲端設定**。
5. 按 **匯入 Google Desktop OAuth JSON** 選剛才的檔案（或手動貼上 Client ID 與 Client Secret）→「儲存」。
6. 按 **使用 Google 帳號登入**。系統瀏覽器會開啟 Google 登入頁；選擇帳號。看到「Google 尚未驗證這個應用程式」時，按「繼續」（這是你自己建立的專案）。在權限頁**確認已勾選雲端硬碟應用程式資料的權限**，再按繼續。
7. 瀏覽器顯示「登入完成」後回到狐吃，狀態會變成「已登入：你的信箱」。

技術細節：Windows 版使用 Google 建議的已安裝應用程式流程——系統瀏覽器、`http://127.0.0.1:隨機埠` 的 loopback 回呼、PKCE（S256）與 state 驗證。不需要固定埠、不需要自己架網站。請務必建立 **Desktop** 類型；不要用 Web 類型，也不要用已停用的「複製貼上授權碼（OOB）」方式。桌面 App 的 Client Secret 依 Google 文件並不被視為機密，但狐吃仍只把它和 refresh token 存在 Windows 的安全儲存，不寫入資料庫或備份檔。

## 4. Android：建立「Android」用戶端與「網頁應用程式」用戶端

Android 版使用 Google 官方的原生登入（透過 Flutter 團隊維護的 `google_sign_in` 套件，底層是 Credential Manager 與 Google Play 服務）。它需要**兩個**用戶端，都建在第 1 步的同一個專案裡：

### 4-1. Android 用戶端（讓 Google 認得這個 APK）

1. 「用戶端」→「建立用戶端」→ 類型選 **Android**。
2. **套件名稱**填：

   ```text
   dev.oufei.huchi
   ```

3. **SHA-1 憑證指紋**：填你實際安裝的那個 APK 的簽章指紋。

   本次交付的 **release APK**（`狐吃-release.apk`）：

   ```text
   83:21:6B:54:4F:C1:0B:AD:29:EC:5B:DE:57:D3:CE:05:B7:F1:8D:98
   ```

   本次交付的 **debug APK**（`狐吃-debug.apk`）若也要用，需**另外再建立一個** Android 用戶端（同套件名稱），SHA-1 填：

   ```text
   B3:D9:54:B3:EF:D0:8F:FC:17:FC:68:7C:5A:D5:05:1A:E2:59:7D:5A
   ```

   這些是公開指紋，不是私鑰。如果你自己重新建置並用別的金鑰簽署，指紋會不同，請查自己的：

   ```powershell
   # 直接看 APK
   & "$env:ANDROID_HOME\build-tools\36.0.0\apksigner.bat" verify --print-certs app-release.apk
   # 或看 keystore
   keytool -list -v -keystore android\local-release.jks -alias shiji-release
   ```

4. 建立。Android 用戶端沒有密鑰，也不需要把它的 ID 填進 App。

### 4-2. 網頁應用程式用戶端（提供 Web Client ID）

1. 再按一次「建立用戶端」→ 類型選 **網頁應用程式（Web application）**，名稱自訂（例如「狐吃 Android 登入用」）。
2. 「已授權的 JavaScript 來源」與「已授權的重新導向 URI」都**留空** → 建立。
3. 複製它的 **用戶端 ID**（形如 `1234567890-xxxxxxxx.apps.googleusercontent.com`）。不需要它的密鑰。

   這個 ID 是 Android 原生登入 SDK 要求的 `serverClientId`。狐吃不會把授權碼送到任何伺服器，你也不需要架設伺服器。

### 4-3. 在手機上設定並登入

1. 開啟 Android 版狐吃 →「設定」→「Google Drive 雲端備份」→ **Google 雲端設定**。
2. 貼上 4-2 的 **Web Client ID** →「儲存」。
3. 按 **使用 Google 帳號登入** → 選擇帳號 → 同意雲端硬碟應用程式資料權限。

注意事項：

- 手機需要有可用的 **Google Play 服務**。
- 若你後來更換 Web Client ID，請把狐吃從最近使用的 App 中完全滑掉再重新開啟（登入 SDK 每次啟動只能初始化一次）。
- Android 用戶端剛建立時，Google 端可能要幾分鐘才生效。

## 5. 上傳、下載與跨裝置移轉

1. 在資料較完整的那台裝置登入後按 **上傳完整備份** → 確認帳號 → 上傳。完成後 App 會比對 Google 回報的檔案大小與 SHA-256，一致才算成功。
2. 每次上傳都是一份**獨立的新版本**（檔名含 UTC 時間），不會覆蓋舊版本。
3. 在另一台裝置登入**同一個 Google 帳號**，按 **重新整理雲端備份** 看到版本清單。
4. 點選一個版本：App 下載 → 檢查大小與 SHA-256 → 完整驗證 JSON（格式、每一筆資料、UUID、關聯、設定）。**到這一步為止本機資料完全沒有變動。**
5. 接著可以選：
   - **存成 JSON**：只把檔案存到你指定的位置；
   - **還原…**：顯示備份內的筆數，再按一次「取代並還原」才會執行。
6. 還原前，App 會先把目前本機資料寫成一份「本機復原副本」；這一步若失敗，還原會直接取消。接著在單一 SQLite 交易內整份取代，任何錯誤都會整筆回滾。
7. 選錯版本時，到「設定」→「備份、還原與匯出」→ **還原上次本機副本** 即可回到還原前的狀態（離線可用，保留最近 5 份）。

**這是「整份備份移轉」，不是自動合併同步。** 還原會取代這台裝置的全部紀錄、設定與目標。兩台裝置都有新資料時，請先各自上傳或匯出，再決定以哪一份為準。

其他說明：

- 備份內容是六個資料表的完整資料（含 UUID、時間欄位與刪除標記）。**不包含**任何登入憑證或 Google OAuth 設定；還原不會改變你登入的帳號。
- App 專用空間（`appDataFolder`）在雲端硬碟網頁上看不到，也無法分享給別人；請在狐吃內查看與下載。它會計入你的 Drive 用量（備份通常只有幾十 KB 到數 MB；上限 50 MB）。
- 在雲端硬碟網頁「設定 → 管理應用程式」對狐吃選「刪除隱藏的應用程式資料」會**刪掉所有雲端備份**。
- 在狐吃按「登出 Google」只清除這台裝置的登入狀態（Windows 會同時向 Google 撤銷權杖），雲端檔案仍保留。也可到 <https://myaccount.google.com/connections> 管理第三方存取權。
- 更換 Google Cloud 專案等於更換 App 身分，會看到另一個（空的）專用空間。

## 6. 疑難排解

| 狀況 | 處理方式 |
|---|---|
| 登入時顯示「存取遭拒：…尚未完成 Google 驗證程序」（403 access_denied） | 你登入的帳號不在 **Test users** 內。回第 2 步第 5 點加入。 |
| Windows 顯示「未授予 Google Drive 應用程式資料權限」 | 同意畫面上沒勾雲端硬碟那一項。重新登入並勾選。 |
| Windows 顯示「Google 權杖請求失敗（…invalid_client）」 | 匯入的不是 Desktop 類型的 JSON，或 Client Secret 不對。重新下載／新增密鑰後再匯入。 |
| Windows 瀏覽器登入後一直轉圈、App 沒反應 | 防火牆或安全軟體擋了本機 `127.0.0.1` 回呼；允許後重試。5 分鐘未完成會自動逾時。 |
| Android 選完帳號就回到 App，顯示登入已取消 | 最常見原因是設定不一致：檢查 ① 套件名稱是否為 `dev.oufei.huchi` ② SHA-1 是否為**正在使用的那個 APK** 的指紋（debug 與 release 不同）③ 貼的是否為 **Web** 用戶端 ID ④ 三個用戶端是否在同一專案 ⑤ Play 服務是否正常。 |
| 上傳或清單顯示 HTTP 403 | Drive API 未啟用、帳號不在 Test users、未授予備份權限，或 Workspace 管理員限制第三方 App。 |
| 顯示「Google 授權已過期或被撤銷」 | 測試中狀態約 7 天過期，或你在 Google 帳號頁撤銷了存取。重新登入即可。 |
| 另一台裝置看不到備份 | 確認兩台登入同一個 Google 帳號、用戶端來自同一個專案，再按重新整理。 |
| 顯示「上傳逾時，無法確認是否完成」 | 先按重新整理看清單裡有沒有剛才的版本，再決定是否重傳；App 不會自動重送。 |
| 顯示校驗失敗或備份內容驗證失敗 | 本機資料沒有變動。改選其他版本，或從來源裝置重新上傳。 |

離線時仍可新增、修改、查看所有資料，並使用本機 JSON 備份；只有 Google 登入、上傳與下載需要網路。

## 7. 官方文件

- Drive App 專用資料空間：<https://developers.google.com/workspace/drive/api/guides/appdata>
- 桌面／已安裝應用程式的 OAuth（loopback、PKCE）：<https://developers.google.com/identity/protocols/oauth2/native-app>
- 設定 OAuth 同意畫面：<https://developers.google.com/workspace/guides/configure-oauth-consent>
- Drive 上傳（resumable）：<https://developers.google.com/workspace/drive/api/guides/manage-uploads>
- Flutter `google_sign_in`（Android 設定）：<https://pub.dev/packages/google_sign_in_android>

## 8. 這份功能驗證到什麼程度

開發時**沒有**任何 Google Cloud 專案或你的帳號可用，因此：

- **已驗證（自動化測試，模擬的 Google 端點）**：Desktop OAuth 的 loopback 回呼、PKCE、state 檢查、scope 檢查、權杖更新與 `invalid_grant` 處理；Drive 清單分頁、上傳 metadata 與 UTF-8 位元組、上傳後校驗、下載大小與 SHA-256 校驗、401 只重試一次、拒絕非 Google 的上傳位址；還原前復原副本、交易回滾。
- **尚未驗證（需要你完成上述設定後實測）**：真實 Google 帳號登入、Android 原生帳號選擇與授權畫面、與真實 Google Drive 之間的上傳／下載、兩台實體裝置之間的移轉。

請不要把「可編譯、模擬測試通過」當成已完成真實雲端驗收。實測結果若與本文件不符，請以實際錯誤訊息對照第 6 節處理。
